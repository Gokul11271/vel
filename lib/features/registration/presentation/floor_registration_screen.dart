import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/destination_category.dart';
import '../../../app/widgets.dart';
import '../../../core/platform/ar_platform.dart';
import '../../../models/ar_pose.dart';
import '../../../models/ar_tracking_state.dart';
import '../../../models/floor.dart';
import '../../../models/navigation_graph.dart';
import '../../../models/navigation_node.dart';
import '../../../navigation_core/graph_validator.dart';
import '../../../navigation_core/registration_engine.dart';
import '../../../services/ar_service.dart';
import '../../../services/repositories/building_repository.dart';
import '../../../services/repositories/firebase_building_repository.dart';
import '../../ar/presentation/ar_status.dart';
import '../../qr/presentation/floor_qr_screen.dart';

class FloorRegistrationScreen extends StatefulWidget {
  final String buildingId;
  final String floorId;
  final String floorName;
  final BuildingRepository repository;

  const FloorRegistrationScreen({
    super.key,
    required this.buildingId,
    required this.floorId,
    required this.floorName,
    required this.repository,
  });

  @override
  State<FloorRegistrationScreen> createState() => _FloorRegistrationScreenState();
}

class _FloorRegistrationScreenState extends State<FloorRegistrationScreen> {
  late final ARService _arService;
  late final RegistrationEngine _engine;

  ARTrackingState _trackingState = ARTrackingState.initializing;
  ARPose _currentPose = const ARPose();
  bool _isCheckingARCore = true;
  bool _isCameraPermissionGranted = false;
  bool _isARSupported = true;

  StreamSubscription<ARTrackingState>? _trackingSubscription;
  StreamSubscription<ARPose>? _poseSubscription;

  /// The anchor of every node, in the same order.
  final List<int> _nodeAnchors = [];
  List<Vector3D> _drawnPoints = [];
  bool _isAdding = false;
  bool _wasFloorWarningShown = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _arService = ARPlatform.instance.createARService();
    _engine = RegistrationEngine();
    _engine.initializeRegistration(
      buildingId: widget.buildingId,
      floorId: widget.floorId,
    );
    _initializeAR();
  }

  Future<void> _initializeAR() async {
    setState(() {
      _isCheckingARCore = true;
    });

    final supported = await _arService.isARSupported();
    if (!mounted) return;

    if (!supported) {
      setState(() {
        _isARSupported = false;
        _isCheckingARCore = false;
        _trackingState = ARTrackingState.error;
      });
      return;
    }

    final hasPermission = await _arService.checkCameraPermission();
    if (!mounted) return;
    if (!hasPermission) {
      final granted = await _arService.requestCameraPermission();
      if (!mounted) return;
      if (!granted) {
        setState(() {
          _isCameraPermissionGranted = false;
          _isCheckingARCore = false;
          _trackingState = ARTrackingState.error;
        });
        return;
      }
    }

    setState(() {
      _isCameraPermissionGranted = true;
      _isCheckingARCore = false;
    });

    await _trackingSubscription?.cancel();
    await _poseSubscription?.cancel();
    if (!mounted) return;
    _trackingSubscription = _arService.trackingStateStream.listen((state) {
      // The state arrives with every pose; only act when it changes.
      if (mounted && state != _trackingState) {
        setState(() {
          _trackingState = state;
        });
        _engine.updateTrackingState(state);
      }
    });

    _poseSubscription = _arService.poseStream.listen((pose) {
      if (mounted) {
        setState(() {
          _currentPose = pose;
        });
        _followAnchors();
      }
    });

    final success = await _arService.startARSession();
    if (mounted) {
      setState(() {
        if (!success) {
          _trackingState = ARTrackingState.error;
        }
      });
    }
  }

  /// Starts a new AR session, also when the last one never started.
  Future<void> _restartAR() async {
    setState(() {
      _trackingState = ARTrackingState.initializing;
      _currentPose = const ARPose(); // Positions of the old session are worthless.
    });
    if (!_isARSupported || !_isCameraPermissionGranted) return _initializeAR();
    final success = await _arService.resetARSession();
    if (mounted && !success) setState(() => _trackingState = ARTrackingState.error);
  }

  @override
  void dispose() {
    _trackingSubscription?.cancel();
    _poseSubscription?.cancel();
    _arService.stopARSession();
    _arService.dispose();
    _engine.dispose();
    super.dispose();
  }

  String get _whyNotReady {
    if (_problem == ArProblem.unsupported) return 'This phone does not support AR, so it cannot map a floor.';
    if (_problem == ArProblem.noCameraPermission) return 'Allow the camera first.';
    if (_trackingState == ARTrackingState.error) return 'AR could not start. Press Reset to try again.';
    return 'The phone does not know its position yet. ${_arService.trackingProblem.advice}';
  }

  /// Adds a node where the phone is now. Returns whether that worked.
  Future<bool> _handleAddNode() async {
    if (_isAdding) return false;
    if (_trackingState != ARTrackingState.tracking) {
      _showWarning(_whyNotReady);
      return false;
    }
    if (_engine.capturedNodes.isEmpty) {
      // Visitors are aligned by facing the poster, so the direction matters.
      if (_currentPose.rotation.headingRadians == null) {
        _showWarning('Hold the phone upright and point it straight at the start poster.');
        return false;
      }
      // A second tap starts anyway: a shiny floor may never be found.
      if (!_arService.isFloorFound && !_wasFloorWarningShown) {
        _wasFloorWarningShown = true;
        _showWarning('The floor is not found yet. Point the phone at the floor for a moment, then face the wall again.');
        return false;
      }
    }

    _isAdding = true;
    try {
      // The anchor says where the phone is at this very moment.
      final anchor = await _arService.addAnchor();
      if (!mounted) return false;
      if (anchor == null) {
        _showWarning('The point could not be fixed in place. Move the phone slowly and try again.');
        return false;
      }
      final problem = _addNodeAt(anchor.pose);
      if (problem != null) {
        await _arService.removeAnchor(anchor.id);
        _showWarning(problem);
        return false;
      }
      _nodeAnchors.add(anchor.id);
    } finally {
      _isAdding = false;
    }
    await _drawPath();
    if (mounted) {
      setState(() {});
      final added = _engine.capturedNodes.length - 1;
      showMessage(context, added == 0 ? 'Start point added' : 'Point $added added');
    }
    return true;
  }

  /// Returns why the node was refused, or null.
  String? _addNodeAt(ARPose pose) {
    if (_engine.capturedNodes.isEmpty) {
      _engine.setStartPoint(pose);
      return _engine.capturedNodes.isEmpty ? 'Registration is not ready yet. Wait a moment and try again.' : null;
    }
    _engine.startWalking();
    final result = _engine.addNode(position: pose.position, rotation: pose.rotation);
    return result.success ? null : result.warningMessage ?? 'The node could not be added.';
  }

  /// AR keeps correcting where the anchors are; the map and arrows follow them.
  void _followAnchors() {
    if (_nodeAnchors.isEmpty || _isSaving || _isAdding) return;
    final poses = _arService.anchorPoses;
    _engine.moveNodes([for (final id in _nodeAnchors) poses[id]]);
    final points = _engine.capturedNodes;
    for (int i = 0; i < points.length && i < _drawnPoints.length; i++) {
      if (points[i].position.distanceTo(_drawnPoints[i]) > 0.01) {
        _drawPath();
        return;
      }
    }
  }

  Future<void> _drawPath() async {
    final points = _drawnPoints = [for (final n in _engine.capturedNodes) n.position];
    if (points.isEmpty) return;
    var end = points.last;
    if (_engine.capturedDestinations.isNotEmpty) {
      final id = _engine.capturedDestinations.last.nodeId;
      end = _engine.capturedNodes.firstWhere((n) => n.nodeId == id).position;
    }
    await _arService.updateNavigationRoute(points, end, showAll: true);
  }

  void _showWarning(String message) {
    if (mounted) showMessage(context, message, isError: true);
  }

  /// Asks before an unsaved walk is thrown away.
  Future<bool> _confirmDiscard() async {
    if (_engine.capturedNodes.isEmpty) return true;
    final discard = await askUser(
      context,
      title: 'Delete this map?',
      text: 'The ${_engine.capturedNodes.length} points you added are not saved yet.',
      confirm: 'Delete',
      cancel: 'Keep mapping',
      isDestructive: true,
    );
    return discard && mounted;
  }

  Future<void> _handleReset() async {
    if (_isSaving || !await _confirmDiscard()) return;
    _engine.initializeRegistration(
      buildingId: widget.buildingId,
      floorId: widget.floorId,
    );
    _nodeAnchors.clear();
    _drawnPoints = [];
    await _restartAR();
  }

  /// Tags belong to the place where the mapper stands, not to the last node.
  static const double _sameSpotMeters = 0.8;

  Future<void> _handleMarkTag(NodeType type) async {
    if (_engine.capturedNodes.isEmpty) {
      _showWarning('Add the start point first.');
      return;
    }

    if (_trackingState != ARTrackingState.tracking) {
      _showWarning(_whyNotReady);
      return;
    }
    if (_currentPose.position.horizontalDistanceTo(_engine.capturedNodes.last.position) >= _sameSpotMeters) {
      if (!await _handleAddNode() || !mounted) return;
    }

    final lastNode = _engine.capturedNodes.last;
    if (lastNode.type == NodeType.start) {
      _showWarning('This is the start point. Walk on first.');
      return;
    }
    if (type == NodeType.destination) return _askDestination(lastNode);
    if (type == NodeType.turn) {
      _engine.markTurn(position: lastNode.position, name: 'Turn ${lastNode.sequence}');
    } else {
      _engine.markDoor(position: lastNode.position, name: 'Door ${lastNode.sequence}');
    }
    setState(() {});
    showMessage(context, type == NodeType.turn ? 'Marked as a turn' : 'Marked as a door');
  }

  Future<void> _askDestination(NavigationNode node) async {
    final others = _engine.capturedDestinations.where((d) => d.nodeId != node.nodeId);
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _DestinationDialog(takenNames: {for (final d in others) d.name.toLowerCase()}),
    );
    if (result == null || !mounted) return;
    final (name, category) = result;
    // AR may have moved the node while the dialog was open.
    final position = _engine.capturedNodes.last.position;
    _engine.markDestination(position: position, name: name, category: category);
    setState(() {});
    showMessage(context, '"$name" added');
  }

  Future<void> _saveAndGenerateQR() async {
    if (_isSaving) return;
    // Check before saving: an unfinished walk must never replace a working map
    // or produce a QR code that leads nowhere. The walk can simply continue.
    if (_engine.capturedDestinations.isEmpty) {
      _showWarning('Add at least one destination: walk to it and tap Destination.');
      return;
    }
    final validationResult = GraphValidator().validateGraph(
      NavigationGraph(
        floorId: widget.floorId,
        nodes: _engine.capturedNodes,
        edges: _engine.capturedEdges,
      ),
      destinations: _engine.capturedDestinations,
    );
    if (!validationResult.isValid) {
      _showWarning('The map is not complete: ${validationResult.errors.first}');
      return;
    }
    setState(() => _isSaving = true);
    _engine.finishAndProcessGraph();

    final existingFloor = await widget.repository.getFloorById(widget.buildingId, widget.floorId);
    final updatedFloor = Floor(
      floorId: existingFloor?.floorId ?? widget.floorId,
      buildingId: existingFloor?.buildingId ?? widget.buildingId,
      floorNumber: existingFloor?.floorNumber ?? 1,
      name: existingFloor?.name ?? widget.floorName,
      origin: _engine.origin ?? existingFloor?.origin,
      nodes: _engine.capturedNodes,
      edges: _engine.capturedEdges,
      destinations: _engine.capturedDestinations,
      registrationStatus: 'ready',
      updatedAt: DateTime.now(),
      createdAt: existingFloor?.createdAt ?? DateTime.now(),
      version: existingFloor?.version ?? 1,
    );

    // The map is stored on this phone first; other phones need the cloud copy.
    final repository = widget.repository;
    bool? isInCloud;
    if (repository is FirebaseBuildingRepository) {
      try {
        await repository.saveFloor(updatedFloor, rethrowCloudErrors: true);
        isInCloud = true;
      } catch (_) {
        isInCloud = false;
      }
    } else {
      await repository.saveFloor(updatedFloor);
    }

    final building = await widget.repository.getBuildingById(widget.buildingId);
    final buildingName = building?.name ?? 'Building';

    if (!mounted) return;

    showMessage(context, 'Floor saved');

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => FloorQrScreen(
          buildingName: buildingName,
          floor: updatedFloor,
          isInCloud: isInCloud,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Messages appear above the buttons, so they never block the next tap.
    return Theme(
      data: Theme.of(context).copyWith(
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          insetPadding: EdgeInsets.fromLTRB(16, 0, 16, 200),
        ),
      ),
      child: PopScope(
        canPop: _engine.capturedNodes.isEmpty,
        onPopInvokedWithResult: (didPop, _) async {
          final navigator = Navigator.of(context);
          if (!didPop && await _confirmDiscard()) navigator.pop();
        },
        child: _buildScreen(),
      ),
    );
  }

  ArProblem? get _problem {
    if (_isCheckingARCore) return null;
    if (!_isARSupported) return ArProblem.unsupported;
    return _isCameraPermissionGranted ? null : ArProblem.noCameraPermission;
  }

  Widget _buildScreen() {
    final problem = _problem;
    return Scaffold(
      appBar: AppBar(title: Text('Map ${widget.floorName}')),
      body: Stack(
        children: [
          ARPlatform.instance.buildARView(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          ArStatusCard(
                            tracking: _trackingState,
                            isChecking: _isCheckingARCore,
                            problem: problem,
                            more: [
                              ('Markers', '${_nodeAnchors.length}'),
                              ('Points', '${_engine.capturedNodes.length}'),
                              ('Destinations', '${_engine.capturedDestinations.length}'),
                            ],
                          ),
                          problem == null
                              ? _buildGuidance()
                              : ArProblemCard(problem: problem, onRetry: _initializeAR),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildActionControls(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuidance() {
    if (_trackingState == ARTrackingState.tracking) {
      if (_engine.capturedNodes.isEmpty && !_arService.isFloorFound) {
        return const MessageCard(
          tone: Tone.primary,
          icon: Icons.threesixty,
          title: 'First show the phone the floor',
          text: 'Point it at the floor and move it slowly. Markers only stay in place once the floor is found.',
        );
      }
      if (_engine.capturedNodes.isEmpty) {
        return const MessageCard(
          tone: Tone.primary,
          icon: Icons.center_focus_strong_outlined,
          title: 'Face the wall for the start poster',
          text: 'Stand at arm\'s length, hold the phone upright and add the start point.',
        );
      }
      return _engine.capturedDestinations.isEmpty
          ? const MessageCard(
              icon: Icons.directions_walk,
              title: 'Walk 1-2 m, then add a point',
              text: 'Also add one at every corner. Markers appear on the floor under you: look back and down to see them.',
            )
          : const MessageCard(
              icon: Icons.add_road,
              title: 'Save, or map another room',
              text: 'For another room, walk back along the markers and add a point at every corner.',
            );
    }
    if (_isCheckingARCore ||
        _trackingState == ARTrackingState.initializing ||
        (_trackingState == ARTrackingState.stopped && _engine.capturedNodes.isEmpty)) {
      return const MessageCard(
        icon: Icons.threesixty,
        title: 'Move the phone slowly',
        text: 'Point it at the floor so it can find its position.',
      );
    }
    if (_trackingState == ARTrackingState.paused) {
      return MessageCard(
        tone: Tone.attention,
        icon: Icons.threesixty,
        title: 'Finding the position',
        text: _arService.trackingProblem.advice,
      );
    }
    return const MessageCard(
      tone: Tone.attention,
      icon: Icons.motion_photos_paused_outlined,
      title: 'AR has stopped',
      text: 'Press Reset to start again.',
    );
  }

  Widget _buildActionControls() {
    final hasStarted = _engine.capturedNodes.isNotEmpty;
    Widget tag(String label, IconData icon, NodeType type) => ActionChip(
          avatar: Icon(icon),
          label: Text(label),
          tooltip: 'Mark this place as a ${label.toLowerCase()}',
          onPressed: () => _handleMarkTag(type),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (hasStarted)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              tag('Destination', Icons.place_outlined, NodeType.destination),
              tag('Turn', Icons.turn_right, NodeType.turn),
              tag('Door', Icons.door_front_door_outlined, NodeType.door),
            ],
          ),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              // Never disabled while tracking is lost: a disabled button is almost
              // invisible over the camera picture. Tapping it says what is wrong.
              onPressed: _isSaving ? null : _handleAddNode,
              icon: const Icon(Icons.add_location_alt_outlined),
              label: Text(hasStarted ? 'Add point ${_engine.capturedNodes.length}' : 'Add start point'),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(onPressed: _handleReset, child: const Text('Reset')),
        ]),
        if (hasStarted)
          BusyButton(
            isBusy: _isSaving,
            onPressed: _saveAndGenerateQR,
            icon: Icons.qr_code_2,
            label: 'Save and create QR code',
            busyLabel: 'Saving...',
          ),
      ],
    );
  }
}

/// Asks for the name and kind of a place; returns both.
class _DestinationDialog extends StatefulWidget {
  /// In lower case.
  final Set<String> takenNames;

  const _DestinationDialog({required this.takenNames});

  @override
  State<_DestinationDialog> createState() => _DestinationDialogState();
}

class _DestinationDialogState extends State<_DestinationDialog> {
  final _name = TextEditingController();
  String _category = destinationCategories.keys.first;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name.');
    } else if (widget.takenNames.contains(name.toLowerCase())) {
      setState(() => _error = 'This floor already has "$name". Visitors need a different name.');
    } else {
      Navigator.of(context).pop((name, _category));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('Add destination'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Name',
                hintText: 'Room 101',
                errorText: _error,
                errorMaxLines: 3,
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            Wrap(spacing: 8, children: [
              for (final MapEntry(key: name, value: icon) in destinationCategories.entries)
                ChoiceChip(
                  avatar: Icon(icon),
                  showCheckmark: false,
                  label: Text(name),
                  selected: name == _category,
                  onSelected: (_) => setState(() => _category = name),
                ),
            ]),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: _submit, child: const Text('Save destination')),
        ],
      );
}
