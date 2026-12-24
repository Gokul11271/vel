import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/app_theme.dart';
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

  int _placedAnchorCount = 0;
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

  /// Adds a node where the phone is now. Returns whether that worked.
  Future<bool> _handleAddNode() async {
    if (_trackingState != ARTrackingState.tracking) {
      if (mounted) {
        ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(
          const SnackBar(
            content: Text('AR tracking is not ready. Move camera slowly until tracking stabilizes.'),
            backgroundColor: Colors.orange,
            duration: Duration(seconds: 2),
          ),
        );
      }
      return false;
    }

    final pose = _currentPose;
    if (_engine.capturedNodes.isEmpty) {
      // Visitors are aligned by facing the poster, so the direction matters.
      if (pose.rotation.headingRadians == null) {
        _showWarning('Hold the phone upright and point it straight at the start poster.');
        return false;
      }
      _engine.setStartPoint(pose);
      if (_engine.capturedNodes.isEmpty) {
        _showWarning('Registration is not ready yet. Wait a moment and try again.');
        return false;
      }
    } else {
      _engine.startWalking();
      final result = _engine.addNode(position: pose.position, rotation: pose.rotation);
      if (!result.success) {
        _showWarning(result.warningMessage ?? 'The node could not be added.');
        return false;
      }
    }

    if (await _arService.addNodeAnchor(pose.position.x, pose.position.y, pose.position.z)) {
      _placedAnchorCount++;
    }

    // Update native 3D route ribbon geometry
    final points = _engine.capturedNodes.map((n) => n.position).toList();
    Vector3D? dest;
    if (_engine.capturedDestinations.isNotEmpty) {
      final lastDestNodeId = _engine.capturedDestinations.last.nodeId;
      final destNode = _engine.capturedNodes.firstWhere(
        (n) => n.nodeId == lastDestNodeId,
        orElse: () => _engine.capturedNodes.last,
      );
      dest = destNode.position;
    }
    await _arService.updateNavigationRoute(
      points,
      dest ?? (points.isNotEmpty ? points.last : const Vector3D()),
    );

    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Colors.greenAccent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _engine.capturedNodes.length == 1
                      ? 'Node 0 (Start Origin) Placed!'
                      : 'Node ${_engine.capturedNodes.length - 1} Added (${_engine.capturedNodes.last.name})',
                ),
              ),
            ],
          ),
          backgroundColor: Colors.grey.shade900,
          duration: const Duration(seconds: 1),
        ),
      );
    }
    return true;
  }

  void _showWarning(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.orange, duration: const Duration(seconds: 2)),
    );
  }

  /// Asks before an unsaved walk is thrown away.
  Future<bool> _confirmDiscard() async {
    if (_engine.capturedNodes.isEmpty) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this map?'),
        content: Text('The ${_engine.capturedNodes.length} nodes you recorded are not saved yet.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('KEEP MAPPING')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    return discard == true && mounted;
  }

  Future<void> _handleReset() async {
    if (_isSaving || !await _confirmDiscard()) return;
    _engine.initializeRegistration(
      buildingId: widget.buildingId,
      floorId: widget.floorId,
    );
    _placedAnchorCount = 0;
    await _restartAR();
  }

  /// Tags belong to the place where the mapper stands, not to the last node.
  static const double _sameSpotMeters = 0.8;

  Future<void> _handleMarkTag(NodeType type) async {
    if (_engine.capturedNodes.isEmpty) {
      ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(
        const SnackBar(content: Text('Add at least one node first before tagging.')),
      );
      return;
    }

    if (_trackingState != ARTrackingState.tracking) {
      _showWarning('AR tracking is not ready. Move the phone slowly and try again.');
      return;
    }
    if (_currentPose.position.horizontalDistanceTo(_engine.capturedNodes.last.position) >= _sameSpotMeters) {
      if (!await _handleAddNode() || !mounted) return;
    }

    final lastNode = _engine.capturedNodes.last;
    if (lastNode.type == NodeType.start) {
      _showWarning('This is the start node. Walk on and add another node to tag.');
      return;
    }
    if (type == NodeType.destination) {
      _showDestinationDialog(lastNode);
    } else if (type == NodeType.turn) {
      _engine.markTurn(position: lastNode.position, name: 'Turn ${lastNode.sequence}');
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(
          SnackBar(content: Text('Node ${lastNode.sequence} tagged as TURN')),
        );
      }
    } else if (type == NodeType.door) {
      _engine.markDoor(position: lastNode.position, name: 'Door ${lastNode.sequence}');
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(
          SnackBar(content: Text('Node ${lastNode.sequence} tagged as DOOR')),
        );
      }
    }
  }

  void _showDestinationDialog(NavigationNode lastNode) {
    final controller = TextEditingController(text: 'Destination ${_engine.capturedDestinations.length + 1}');
    String? error;
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        backgroundColor: AppTheme.cardDark,
        title: const Text('Mark Destination Node', style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tagging Node ${lastNode.sequence} at [${lastNode.position.x.toStringAsFixed(1)}, ${lastNode.position.z.toStringAsFixed(1)}]:',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Destination Name (e.g. Room 101, Lobby)',
                errorText: error,
                errorMaxLines: 2,
                labelStyle: const TextStyle(color: AppTheme.primaryCyan),
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.white24),
                  borderRadius: BorderRadius.circular(10),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: AppTheme.primaryCyan),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('CANCEL', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryCyan),
            onPressed: () {
              final name = controller.text.trim();
              final isTaken = _engine.capturedDestinations.any(
                (d) => d.nodeId != lastNode.nodeId && d.name.toLowerCase() == name.toLowerCase());
              if (name.isEmpty || isTaken) {
                setDialogState(() => error = name.isEmpty
                    ? 'Enter a name.'
                    : 'This floor already has "$name". Visitors need a different name.');
              } else {
                _engine.markDestination(position: lastNode.position, name: name);
                Navigator.of(context).pop();
                if (mounted) {
                  setState(() {});
                  ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(
                    SnackBar(content: Text('Destination "$name" tagged at Node ${lastNode.sequence}')),
                  );
                }
              }
            },
            child: const Text('SAVE DESTINATION', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      )),
    );
  }

  Future<void> _saveAndGenerateQR() async {
    if (_isSaving) return;
    // Check before saving: an unfinished walk must never replace a working map
    // or produce a QR code that leads nowhere. The walk can simply continue.
    if (_engine.capturedDestinations.isEmpty) {
      _showWarning('Add at least one destination: walk to it, add a node, then tap MARK DESTINATION.');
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

    ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(
      const SnackBar(
        backgroundColor: Colors.green,
        content: Text('Floor saved. Hang this QR code where you started.'),
      ),
    );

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

  Widget _buildScreen() {
    return Scaffold(
      appBar: AppBar(
        title: Text('Register: ${widget.floorName}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _handleReset,
            tooltip: 'Start registration again',
          )
        ],
      ),
      body: Stack(
        children: [
          // Native Golden Reference ARView / Camera Surface PlatformView
          ARPlatform.instance.buildARView(),

          // AR Overlay Controls & HUD
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(children: [
                        _buildDiagnosticsPanel(),
                        const SizedBox(height: 12),
                        _buildGuidanceCard(),
                      ]),
                    ),
                  ),
                  if (!_isCameraPermissionGranted && !_isCheckingARCore && _isARSupported)
                    _buildPermissionErrorCard(),
                  if (!_isARSupported && !_isCheckingARCore)
                    _buildUnsupportedCard(),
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

  Widget _buildDiagnosticsPanel() {
    final arCoreText = _isCheckingARCore
        ? 'CHECKING...'
        : (_isARSupported ? 'READY' : 'UNSUPPORTED');
    final cameraText = _isCameraPermissionGranted ? 'GRANTED' : 'DENIED';
    final trackingText = _trackingState.displayName.toUpperCase();
    final anchorText = _placedAnchorCount > 0 ? 'ACTIVE ($_placedAnchorCount)' : 'NONE';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.cardDark.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.monitor_heart_rounded, size: 16, color: AppTheme.primaryCyan),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'AR DIAGNOSTICS & FLOOR MODULE',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryCyan,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              _buildDiagItem('ARCore', arCoreText, _isARSupported ? Colors.greenAccent : Colors.redAccent),
              _buildDiagItem('Camera', cameraText, _isCameraPermissionGranted ? Colors.greenAccent : Colors.redAccent),
              _buildDiagItem('Tracking', trackingText, _getTrackingColor()),
              _buildDiagItem('Anchors', anchorText, _placedAnchorCount > 0 ? Colors.greenAccent : Colors.white54),
              _buildDiagItem('Nodes', '${_engine.capturedNodes.length}', AppTheme.primaryCyan),
            ],
          ),
        ],
      ),
    );
  }

  Color _getTrackingColor() {
    switch (_trackingState) {
      case ARTrackingState.tracking:
        return Colors.greenAccent;
      case ARTrackingState.initializing:
        return Colors.orangeAccent;
      case ARTrackingState.paused:
        return Colors.amber;
      case ARTrackingState.error:
      case ARTrackingState.stopped:
        return Colors.redAccent;
    }
  }

  Widget _buildDiagItem(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Colors.white54),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildGuidanceCard() {
    String title = '';
    String description = '';

    if (_isCheckingARCore) {
      title = 'Checking ARCore...';
      description = 'Verifying AR capabilities on your device.';
    } else if (!_isARSupported) {
      title = 'ARCore Unsupported';
      description = 'This device does not support PATHLUME AR.';
    } else if (!_isCameraPermissionGranted) {
      title = 'Camera Permission Needed';
      description = 'Grant camera permission to start AR registration.';
    } else if (_trackingState == ARTrackingState.initializing) {
      title = 'Tracking: INITIALIZING';
      description = 'Move your phone slowly to scan the environment.';
    } else if (_trackingState == ARTrackingState.tracking) {
      if (_engine.capturedNodes.isEmpty) {
        title = 'Tracking: TRACKING';
        description = 'Stand at arm\'s length from the wall where the start poster will hang and face it. Hold the phone upright, then add the start node.';
      } else {
        title = 'Nodes Registered: ${_engine.capturedNodes.length}';
        description = _engine.capturedDestinations.isEmpty
            ? 'Markers are placed on the floor under you: look back and down to see them. Walk 1-2 m and add the next node.'
            : 'Save now, or map another room: walk back along the markers and add a node at every corner.';
      }
    } else if (_trackingState == ARTrackingState.stopped && _engine.capturedNodes.isEmpty) {
      title = 'Starting the AR camera...';
      description = 'Point the phone at the floor and move it slowly.';
    } else {
      title = 'Tracking: ${_trackingState.displayName.toUpperCase()}';
      description = 'Re-orient phone or press RESET to restart session.';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.cardDark.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.primaryCyan.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            description,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionErrorCard() {
    return Card(
      color: Colors.red.shade900.withValues(alpha: 0.9),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            const Icon(Icons.camera_alt_outlined, color: Colors.white, size: 40),
            const SizedBox(height: 8),
            const Text(
              'Camera Permission Required',
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
            ),
            const SizedBox(height: 4),
            const Text(
              'Camera permission is required for PATHLUME AR floor registration.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _initializeAR,
              child: const Text('GRANT PERMISSION'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnsupportedCard() {
    return Card(
      color: Colors.amber.shade900.withValues(alpha: 0.9),
      child: const Padding(
        padding: EdgeInsets.all(16.0),
        child: Column(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.white, size: 40),
            SizedBox(height: 8),
            Text(
              'This device does not support PATHLUME AR.',
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 4),
            Text(
              'Google ARCore is not available on this Android device.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionControls() {
    return Column(
      children: [
        if (_engine.capturedNodes.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.place_rounded, size: 16, color: Colors.greenAccent),
                  label: const Text('MARK DESTINATION', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  backgroundColor: AppTheme.cardDark,
                  side: const BorderSide(color: Colors.greenAccent),
                  onPressed: () => _handleMarkTag(NodeType.destination),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.turn_right_rounded, size: 16, color: AppTheme.primaryCyan),
                  label: const Text('MARK TURN', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  backgroundColor: AppTheme.cardDark,
                  side: const BorderSide(color: AppTheme.primaryCyan),
                  onPressed: () => _handleMarkTag(NodeType.turn),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.door_front_door_rounded, size: 16, color: Colors.purpleAccent),
                  label: const Text('MARK DOOR', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  backgroundColor: AppTheme.cardDark,
                  side: const BorderSide(color: Colors.purpleAccent),
                  onPressed: () => _handleMarkTag(NodeType.door),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  backgroundColor: AppTheme.primaryCyan,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: (_trackingState == ARTrackingState.tracking && _isARSupported)
                    ? _handleAddNode
                    : null,
                icon: const Icon(Icons.add_location_alt_rounded),
                label: Text(
                  _engine.capturedNodes.isEmpty
                      ? '+ ADD START NODE (NODE 0)'
                      : '+ ADD NODE (${_engine.capturedNodes.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                side: const BorderSide(color: AppTheme.primaryCyan),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _handleReset,
              child: const Text('RESET', style: TextStyle(color: AppTheme.primaryCyan, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        if (_engine.capturedNodes.isNotEmpty) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                backgroundColor: Colors.greenAccent,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _isSaving ? null : _saveAndGenerateQR,
              icon: const Icon(Icons.check_circle_rounded),
              label: Text(
                _isSaving ? 'SAVING...' : 'SAVE ROUTE & GENERATE QR',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
