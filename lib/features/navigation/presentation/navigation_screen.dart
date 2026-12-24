import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../app/app_theme.dart';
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
      if (mounted) {
        setState(() {
          _session = session;
        });
      }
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
    await _navigationService.startNavigation(
      buildingId: widget.buildingId,
      floorId: widget.floorId,
      destinationId: widget.destination.destinationId,
    );
  }

  String? get _errorText {
    if (_startError != null) return _startError;
    if (_localizationService.state == LocalizationState.error) {
      return _localizationService.errorMessage ?? 'Could not find your position.';
    }
    if (_session?.navigationState == NavigationState.error) {
      return 'No walkable route to ${widget.destination.name} was found.';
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
    if (_session?.navigationState == NavigationState.arrived) {
      _navigationService.stopNavigation();
      return true;
    }
    final shouldStop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop Navigation?'),
        content: Text('Are you sure you want to end active navigation to "${widget.destination.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('STOP NAVIGATION'),
          ),
        ],
      ),
    );
    if (shouldStop == true) {
      _navigationService.stopNavigation();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _confirmExitNavigation();
        if (shouldPop && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('AR Nav: ${widget.destination.name}'),
          actions: [
            if (kDebugMode) Row(
              children: [
                const Text('TEST', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                Switch(
                  value: _isTestMode,
                  onChanged: _toggleTestMode,
                  activeThumbColor: AppTheme.primaryCyan,
                ),
              ],
            ),
            if (kDebugMode) IconButton(
              icon: const Icon(Icons.bug_report_rounded),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => NavigationDiagnosticsScreen(
                      buildingName: widget.buildingName,
                      floorName: widget.floorName,
                      navigationService: _navigationService,
                    ),
                  ),
                );
              },
              tooltip: 'Developer Diagnostics',
            ),
          ],
        ),
        body: Stack(
          children: [
            _buildARView(),
            if (_isLoading)
              Container(
                color: Colors.black87,
                child: const Center(child: CircularProgressIndicator()),
              ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  children: [
                    Expanded(child: SingleChildScrollView(child: Column(children: [
                    if (_isTestMode) _buildSimulationBadge(),
                    if (_localizationService.state == LocalizationState.lost)
                      _buildTrackingPausedWarning(),
                    if (_errorText != null)
                      _buildErrorCard(_errorText!)
                    else if (_localizationService.state == LocalizationState.waitingForQrPose)
                      _buildAlignCard()
                    else if (_navigationStarted) ...[
                      _buildLookAroundCard() ?? _buildTurnInstructionHeader(),
                      const SizedBox(height: 16),
                      _buildNavigationStateCard(),
                    ],
                    ]))),
                    if (_session?.navigationState == NavigationState.arrived)
                      _buildArrivalBanner(),
                    if (_isTestMode) _buildSimulatedMovementControl(),
                    const SizedBox(height: 16),
                    _buildBottomControls(),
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

  Widget _buildSimulationBadge() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.amber.shade900.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.amberAccent),
      ),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.science_rounded, color: Colors.amberAccent, size: 16),
          SizedBox(width: 8),
          Text(
            'SIMULATION MODE ACTIVE (DEV TESTING ONLY)',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackingPausedWarning() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.orange.shade900.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.orangeAccent),
      ),
      child: const Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: Colors.orangeAccent, size: 18),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'AR tracking paused. Point the camera at the floor ahead and move slowly.',
              style: TextStyle(fontSize: 11, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(Color border, List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border, width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  Widget _buildAlignCard() {
    return _buildCard(AppTheme.primaryCyan, [
      const Text(
        'Stand at the start poster',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
      ),
      const SizedBox(height: 8),
      const Text(
        'Face the poster at arm\'s length, hold the phone upright and point it straight at the code. Then tap the button.',
        style: TextStyle(fontSize: 14, color: Colors.white70),
      ),
      const SizedBox(height: 16),
      ValueListenableBuilder<bool>(
        valueListenable: _localizationService.canAlign,
        builder: (context, ready, _) => SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: ready ? _localizationService.confirmAlignment : null,
            icon: const Icon(Icons.my_location_rounded),
            label: Text(ready ? 'I AM FACING THE POSTER' : 'MOVE THE PHONE SLOWLY...'),
          ),
        ),
      ),
    ]);
  }

  Widget _buildErrorCard(String message) {
    return _buildCard(Colors.redAccent, [
      Text(message, style: const TextStyle(fontSize: 15, color: Colors.white)),
      const SizedBox(height: 16),
      ElevatedButton.icon(
        onPressed: _retry,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('TRY AGAIN'),
      ),
    ]);
  }

  /// A turn is announced from this far away; before that the user goes straight.
  static const double _turnAnnounceMeters = 3.0;

  /// The arrows are only visible when the phone points along the path.
  Widget? _buildLookAroundCard() {
    final isOffRoute = _session?.navigationState == NavigationState.offRoute;
    if (!isOffRoute && _session?.navigationState != NavigationState.navigating) return null;
    final bearing = _session?.pathBearingRadians;
    final degrees = (bearing ?? 0) * 180 / pi;
    // Off the route, "go straight" and the turns of the route mean nothing.
    if (!isOffRoute && degrees.abs() < 50) return null;
    final (title, icon) = degrees.abs() < 50
        ? ('GO BACK TO THE ARROWS', Icons.arrow_upward_rounded)
        : degrees.abs() > 130
            ? ('TURN AROUND', Icons.u_turn_left_rounded)
            : degrees > 0
                ? ('TURN TO YOUR RIGHT', Icons.turn_right_rounded)
                : ('TURN TO YOUR LEFT', Icons.turn_left_rounded);
    return _buildCard(Colors.amberAccent, [
      Row(children: [
        Icon(icon, size: 40, color: Colors.amberAccent),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
            Text(
              isOffRoute
                  ? 'You have left the route. Go back until you see the arrows on the floor.'
                  : 'The path is not in front of you. Point the phone slightly down to see the arrows on the floor.',
              style: const TextStyle(fontSize: 13, color: Colors.white70),
            ),
          ]),
        ),
      ]),
    ]);
  }

  Widget _buildTurnInstructionHeader() {
    final nextInstruction = _session?.nextInstruction ?? TurnInstruction.straight;
    final distanceToTurn = _session?.distanceToTurnMeters;
    final isTurnFarAway = distanceToTurn != null && distanceToTurn > _turnAnnounceMeters;
    final instruction = isTurnFarAway ? TurnInstruction.straight : nextInstruction;
    final dist = _session?.distanceRemainingMeters ?? 0.0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.cardDark,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.primaryCyan.withValues(alpha: 0.5), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primaryCyan.withValues(alpha: 0.15),
            blurRadius: 15,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              color: AppTheme.primaryCyan,
              shape: BoxShape.circle,
            ),
            child: Icon(
              _getInstructionIcon(instruction),
              size: 36,
              color: Colors.black,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  instruction.displayName.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                if (isTurnFarAway)
                  Text(
                    '${nextInstruction.displayName} in ${distanceToTurn.round()} m',
                    style: const TextStyle(fontSize: 14, color: Colors.white70),
                  ),
                const SizedBox(height: 4),
                Text(
                  '${dist.toStringAsFixed(1)} meters remaining',
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppTheme.primaryCyan,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _getInstructionIcon(TurnInstruction inst) {
    switch (inst) {
      case TurnInstruction.straight:
        return Icons.arrow_upward_rounded;
      case TurnInstruction.slightLeft:
        return Icons.turn_slight_left_rounded;
      case TurnInstruction.left:
        return Icons.turn_left_rounded;
      case TurnInstruction.slightRight:
        return Icons.turn_slight_right_rounded;
      case TurnInstruction.right:
        return Icons.turn_right_rounded;
      case TurnInstruction.uTurn:
        return Icons.u_turn_left_rounded;
      case TurnInstruction.arriving:
        return Icons.check_circle_rounded;
    }
  }

  Widget _buildNavigationStateCard() {
    final navState = _session?.navigationState ?? NavigationState.idle;
    final locState = _localizationService.state;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.cardDark.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: _buildInfoItem('DESTINATION', widget.destination.name)),
          const SizedBox(width: 12),
          _buildInfoItem('NAV STATE', navState.displayName, _getNavStateColor(navState)),
          const SizedBox(width: 12),
          _buildInfoItem('AR TRACKING', locState.displayName, Colors.greenAccent),
        ],
      ),
    );
  }

  Color _getNavStateColor(NavigationState state) {
    switch (state) {
      case NavigationState.navigating:
        return Colors.greenAccent;
      case NavigationState.arrived:
        return AppTheme.primaryCyan;
      case NavigationState.offRoute:
      case NavigationState.relocalizing:
        return Colors.amberAccent;
      case NavigationState.error:
        return Colors.redAccent;
      default:
        return Colors.white70;
    }
  }

  Widget _buildInfoItem(String label, String val, [Color color = Colors.white]) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.white54)),
        const SizedBox(height: 2),
        Text(
          val,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color),
        ),
      ],
    );
  }

  Widget _buildArrivalBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.green.shade900.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.greenAccent),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.stars_rounded, color: Colors.amberAccent, size: 36),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'YOU HAVE ARRIVED!',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    Text(
                      'Destination (${widget.destination.name}) reached.',
                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.greenAccent,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onPressed: () {
                _navigationService.stopNavigation();
                Navigator.of(context).pop();
              },
              icon: const Icon(Icons.check_circle_rounded),
              label: const Text('DONE', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSimulatedMovementControl() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.blueGrey.shade900.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text('SIMULATE USER STEP:', style: TextStyle(fontSize: 11, color: Colors.white70)),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.accentBlue),
            onPressed: () {
              if (_arService is SimulatedARService) {
                (_arService as SimulatedARService).advanceSimulatedPose();
              }
            },
            icon: const Icon(Icons.directions_walk_rounded, size: 16),
            label: const Text('WALK FORWARD', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmRealign() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Go back to the start poster?'),
        content: const Text(
          'Re-align if the arrows no longer match the corridor. It only works at the start poster you scanned.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('CANCEL')),
          ElevatedButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('RE-ALIGN')),
        ],
      ),
    );
    if (confirmed == true && mounted) await _localizationService.requestRelocalization();
  }

  Widget _buildBottomControls() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.all(16),
              side: const BorderSide(color: AppTheme.primaryCyan),
            ),
            onPressed: _navigationStarted ? _confirmRealign : null,
            icon: const Icon(Icons.my_location_rounded, color: AppTheme.primaryCyan),
            label: const Text('RE-ALIGN', style: TextStyle(color: AppTheme.primaryCyan)),
          ),
        ),
        const SizedBox(width: 12),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.red.shade900,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.all(16),
          ),
          onPressed: () async {
            final shouldExit = await _confirmExitNavigation();
            if (shouldExit && mounted) {
              Navigator.of(context).pop();
            }
          },
          icon: const Icon(Icons.stop_rounded),
          label: const Text('EXIT NAV'),
        ),
      ],
    );
  }
}
