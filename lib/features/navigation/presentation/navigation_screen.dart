import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../app/widgets.dart';
import '../../../core/platform/ar_platform.dart';
import '../../../models/destination.dart';
import '../../../models/localization_state.dart';
import '../../../models/navigation_session.dart';
import '../../../models/qr_payload.dart';
import '../../../navigation_core/route_projector.dart';
import '../../../services/ar_service.dart';
import '../../../services/localization/localization_service.dart';
import '../../../services/navigation/navigation_service.dart';
import '../../../services/qr/qr_localization_provider.dart';
import '../../../services/qr/simulated_qr_localization_provider.dart';
import '../../../services/repositories/building_repository.dart';
import '../../../services/simulated_ar_service.dart';
import 'destination_list.dart';
import 'direction_pointer.dart';
import 'navigation_diagnostics_screen.dart';
import '../../localization/presentation/qr_scanner_screen.dart';

class NavigationScreen extends StatefulWidget {
  final String buildingId;
  final String floorId;
  final String buildingName;
  final String floorName;
  final Destination destination;
  final BuildingRepository repository;
  final QRPayload? qrPayload;

  const NavigationScreen({
    super.key,
    required this.buildingId,
    required this.floorId,
    required this.buildingName,
    required this.floorName,
    required this.destination,
    required this.repository,
    this.qrPayload,
  });

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  bool _isLoading = true;
  bool _isTestMode = false;
  bool _navigationStarted = false;
  String? _startError;

  late ARService _arService;
  late QRLocalizationProvider _qrProvider;
  late LocalizationService _localizationService;
  late NavigationService _navigationService;

  late Destination _destination = widget.destination;
  NavigationSession? _session;
  QRPayload? _scannedPayload;
  StreamSubscription<NavigationSession>? _navSessionSub;
  StreamSubscription<LocalizationState>? _locStateSub;

  @override
  void initState() {
    super.initState();
    _initServices();
    _startSession();
  }

  void _initServices() {
    _navSessionSub?.cancel();
    _locStateSub?.cancel();

    if (_isTestMode) {
      _arService = SimulatedARService();
      _qrProvider = SimulatedQRLocalizationProvider(
        targetBuildingId: widget.buildingId,
        targetFloorId: widget.floorId,
      );
    } else {
      _arService = ARPlatform.instance.createARService();
      _qrProvider = AndroidQRLocalizationProvider();
    }

    _localizationService = LocalizationService(
      arService: _arService,
      qrProvider: _qrProvider,
      repository: widget.repository,
    );

    _navigationService = NavigationService(
      localizationService: _localizationService,
      repository: widget.repository,
      arService: _arService,
    );

    _navSessionSub = _navigationService.sessionStream.listen((session) {
      if (!mounted) return;
      final hadArrived = _hasArrived;
      setState(() => _session = session);
      if (_hasArrived && !hadArrived) HapticFeedback.heavyImpact();
    });

    _locStateSub = _localizationService.stateStream.listen((locState) {
      if (!mounted) return;
      setState(() {});
      if (locState == LocalizationState.tracking) _startNavigationOnce();
    });
  }

  Future<void> _startSession() async {
    setState(() {
      _isLoading = true;
      _startError = null;
      _navigationStarted = false;
    });
    final localization = _localizationService;
    bool isCurrent() => mounted && identical(localization, _localizationService);

    final payload = widget.qrPayload ?? _scannedPayload ?? (_isTestMode ? null : await _promptQrScanPayload());
    if (!mounted || !isCurrent()) return;
    if (payload == null && !_isTestMode) {
      Navigator.of(context).pop(); // The user backed out of the scanner.
      return;
    }
    _scannedPayload = payload;

    final arProblem = await _checkARRequirements();
    if (!mounted || !isCurrent()) return;
    if (arProblem == null) {
      await localization.startLocalizationSession(
        buildingId: widget.buildingId,
        floorId: widget.floorId,
        payload: payload,
      );
    }
    if (isCurrent()) {
      setState(() {
        _startError = arProblem;
        _isLoading = false;
      });
    }
  }

  Future<String?> _checkARRequirements() async {
    if (!await _arService.isARSupported()) {
      return 'This phone does not support AR navigation (Google ARCore).';
    }
    if (!await _arService.checkCameraPermission() && !await _arService.requestCameraPermission()) {
      return 'Camera access is needed to show the path. Allow it and try again.';
    }
    return null;
  }

  /// The route needs the user's position, so it starts after alignment.
  Future<void> _startNavigationOnce() async {
    if (_navigationStarted) return;
    _navigationStarted = true;
    await _navigateToDestination();
  }

  Future<void> _navigateToDestination() => _navigationService.startNavigation(
        buildingId: widget.buildingId,
        floorId: widget.floorId,
        destinationId: _destination.destinationId,
      );

  bool get _hasArrived => _session?.navigationState == NavigationState.arrived;

  String? get _errorText {
    if (_startError != null) return _startError;
    if (_localizationService.state == LocalizationState.error) {
      return _localizationService.errorMessage ?? 'Could not find your position.';
    }
    if (_session?.navigationState == NavigationState.error) {
      return 'No walkable route to ${_destination.name} was found.';
    }
    return null;
  }

  Future<void> _retry() async {
    await _disposeServices();
    if (!mounted) return;
    _initServices();
    await _startSession();
  }

  Future<void> _disposeServices() async {
    _navSessionSub?.cancel();
    _locStateSub?.cancel();
    _navigationService.dispose();
    _localizationService.dispose();
    _session = null;
    // Closing the session releases the camera for the QR scanner.
    final arService = _arService;
    await arService.stopARSession();
    arService.dispose();
  }

  Future<QRPayload?> _promptQrScanPayload() async {
    return await Navigator.of(context).push<QRPayload>(
      MaterialPageRoute(
        builder: (_) => QrScannerScreen(
          buildingId: widget.buildingId,
          floorId: widget.floorId,
          floorName: widget.floorName,
          repository: widget.repository,
        ),
      ),
    );
  }

  void _toggleTestMode(bool val) {
    setState(() => _isTestMode = val);
    _retry();
  }

  @override
  void dispose() {
    _disposeServices();
    super.dispose();
  }

  Future<bool> _confirmExitNavigation() async {
    if (_hasArrived ||
        await askUser(
          context,
          title: 'Stop navigation?',
          text: 'The arrows to ${_destination.name} disappear.',
          confirm: 'Stop',
          cancel: 'Keep going',
        )) {
      _navigationService.stopNavigation();
      return true;
    }
    return false;
  }

  Future<void> _exit() async {
    if (await _confirmExitNavigation() && mounted) Navigator.of(context).pop();
  }

  /// The phone still knows where it is, so there is no need to scan again.
  Future<void> _goToAnotherRoom() async {
    final others = [
      for (final d in await widget.repository.getDestinations(widget.buildingId, widget.floorId))
        if (d.destinationId != _destination.destinationId) d,
    ];
    if (!mounted) return;
    if (others.isEmpty) return showMessage(context, 'This floor has no other destinations.');
    final chosen = await showModalBottomSheet<Destination>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: DestinationList(destinations: others, onSelected: Navigator.of(context).pop),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _destination = chosen);
    await _navigateToDestination();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exit();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_destination.name),
          actions: [if (kDebugMode) _buildDeveloperMenu()],
        ),
        body: Stack(
          children: [
            _buildARView(),
            if (_isLoading) const Center(child: Card(child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ))),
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
                            if (_isTestMode)
                              const MessageCard(icon: Icons.science_outlined, title: 'Simulated walking, not real AR'),
                            if (_localizationService.state == LocalizationState.lost)
                              MessageCard(
                                tone: Tone.attention,
                                icon: Icons.motion_photos_paused_outlined,
                                title: 'The camera lost its position',
                                text: _arService.trackingProblem.advice,
                              ),
                            // Screen readers announce a new instruction by themselves.
                            Semantics(liveRegion: true, child: _buildGuidance()),
                          ],
                        ),
                      ),
                    ),
                    ..._buildProgress(),
                    const SizedBox(height: 8),
                    if (_isTestMode) ...[_buildSimulatedStep(), const SizedBox(height: 8)],
                    _hasArrived ? _buildArrival() : _buildBottomControls(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildARView() => _isTestMode ? const SizedBox.shrink() : ARPlatform.instance.buildARView();

  Widget _buildDeveloperMenu() {
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Developer tools',
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => NavigationDiagnosticsScreen(
                buildingName: widget.buildingName,
                floorName: widget.floorName,
                navigationService: _navigationService,
              ),
            ),
          ),
          child: const Text('Diagnostics'),
        ),
        CheckedPopupMenuItem(
          value: () => _toggleTestMode(!_isTestMode),
          checked: _isTestMode,
          child: const Text('Simulate walking'),
        ),
      ],
    );
  }

  /// The one thing the visitor has to do now.
  Widget _buildGuidance() {
    final error = _errorText;
    if (error != null) {
      return MessageCard(tone: Tone.error, icon: Icons.error_outline, title: error, children: [
        FilledButton.icon(onPressed: _retry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      ]);
    }
    if (_localizationService.state == LocalizationState.waitingForQrPose) return _buildAlignCard();
    if (!_navigationStarted || _hasArrived) return const SizedBox.shrink();
    return _buildLookAroundCard() ?? _buildInstructionCard();
  }

  Widget _buildAlignCard() {
    return MessageCard(
      tone: Tone.primary,
      icon: Icons.center_focus_strong_outlined,
      title: 'Stand at the start poster',
      text: 'Face it at arm\'s length, hold the phone upright and point it straight at the code.',
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: _localizationService.canAlign,
          builder: (context, ready, _) => ready
              ? FilledButton.icon(
                  onPressed: _localizationService.confirmAlignment,
                  icon: const Icon(Icons.my_location),
                  label: const Text('I am facing the poster'),
                )
              : StreamBuilder(
                  stream: _arService.poseStream,
                  builder: (context, _) => Text('Not ready yet. ${_arService.trackingProblem.advice}'),
                ),
        ),
      ],
    );
  }

  /// A turn is announced from this far away; before that the user goes straight.
  static const double _turnAnnounceMeters = 3.0;

  /// The arrows are only visible when the phone points along the path.
  Widget? _buildLookAroundCard() {
    final isOffRoute = _session?.navigationState == NavigationState.offRoute;
    if (!isOffRoute && _session?.navigationState != NavigationState.navigating) return null;
    final degrees = (_session?.pathBearingRadians ?? 0) * 180 / pi;
    // Off the route, "go straight" and the turns of the route mean nothing.
    if (!isOffRoute && degrees.abs() < 50) return null;
    final (title, icon) = degrees.abs() < 50
        ? ('Go back to the arrows', Icons.arrow_upward)
        : degrees.abs() > 130
            ? ('Turn around', Icons.u_turn_left)
            : degrees > 0
                ? ('Turn to your right', Icons.turn_right)
                : ('Turn to your left', Icons.turn_left);
    return MessageCard(
      tone: Tone.attention,
      icon: icon,
      title: title,
      text: isOffRoute
          ? 'You have left the route. Go back until you see the arrows on the floor.'
          : 'The path is not in front of you. Point the phone slightly down to see the arrows on the floor.',
    );
  }

  Widget _buildInstructionCard() {
    final next = _session?.nextInstruction ?? TurnInstruction.straight;
    final distanceToTurn = _session?.distanceToTurnMeters;
    final isTurnFarAway = distanceToTurn != null && distanceToTurn > _turnAnnounceMeters;
    final instruction = isTurnFarAway ? TurnInstruction.straight : next;
    return MessageCard(
      icon: _getInstructionIcon(instruction),
      title: _sentenceCase(instruction.displayName),
      text: isTurnFarAway ? '${_sentenceCase(next.displayName)} in ${distanceToTurn.round()} m' : null,
    );
  }

  static String _sentenceCase(String text) => text[0] + text.substring(1).toLowerCase();

  IconData _getInstructionIcon(TurnInstruction instruction) => switch (instruction) {
        TurnInstruction.straight => Icons.arrow_upward,
        TurnInstruction.slightLeft => Icons.turn_slight_left,
        TurnInstruction.left => Icons.turn_left,
        TurnInstruction.slightRight => Icons.turn_slight_right,
        TurnInstruction.right => Icons.turn_right,
        TurnInstruction.uTurn => Icons.u_turn_left,
        TurnInstruction.arriving => Icons.flag_outlined,
      };

  Widget _buildArrival() {
    return MessageCard(
      tone: Tone.primary,
      icon: Icons.check_circle_outline,
      title: 'You have arrived',
      text: 'This is ${_destination.name}.',
      children: [
        OutlinedButton.icon(
          onPressed: _goToAnotherRoom,
          icon: const Icon(Icons.alt_route),
          label: const Text('Go to another room'),
        ),
        const SizedBox(height: 8),
        FilledButton(onPressed: _exit, child: const Text('Done')),
      ],
    );
  }

  /// The pointer and the distance stay on screen for the whole walk.
  List<Widget> _buildProgress() {
    final session = _session;
    final state = session?.navigationState;
    if (session == null ||
        _localizationService.state != LocalizationState.tracking ||
        (state != NavigationState.navigating && state != NavigationState.offRoute)) {
      return const [];
    }
    final bearing = session.pathBearingRadians;
    final remaining = session.distanceRemainingMeters;
    final total = session.activeRoute?.totalDistance ?? 0;
    return [
      if (bearing != null) ExcludeSemantics(child: Center(child: DirectionPointer(bearingRadians: bearing))),
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text('${remaining.round()} m to go', style: Theme.of(context).textTheme.titleMedium),
              ExcludeSemantics(
                child: LinearProgressIndicator(value: total > 0 ? (1 - remaining / total).clamp(0.0, 1.0) : 0),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _buildSimulatedStep() {
    return FilledButton.tonalIcon(
      onPressed: () {
        final service = _arService;
        if (service is SimulatedARService) service.advanceSimulatedPose();
      },
      icon: const Icon(Icons.directions_walk),
      label: const Text('Simulate one step'),
    );
  }

  Future<void> _confirmRealign() async {
    final confirmed = await askUser(
      context,
      title: 'Go back to the start poster?',
      text: 'Line up again if the arrows no longer match the corridor. This only works at the poster you scanned.',
      confirm: 'I am at the poster',
    );
    if (confirmed && mounted) await _localizationService.requestRelocalization();
  }

  Widget _buildBottomControls() {
    return Row(children: [
      if (_navigationStarted) ...[
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: _confirmRealign,
            icon: const Icon(Icons.my_location),
            label: const Text('Line up again'),
          ),
        ),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: FilledButton.tonalIcon(onPressed: _exit, icon: const Icon(Icons.close), label: const Text('Stop')),
      ),
    ]);
  }
}
