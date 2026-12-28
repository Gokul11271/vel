import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/widgets.dart';
import '../../../core/platform/ar_platform.dart';
import '../../../models/ar_pose.dart';
import '../../../models/ar_tracking_state.dart';
import '../../../services/ar_service.dart';
import 'ar_status.dart';

class ArTestScreen extends StatefulWidget {
  const ArTestScreen({super.key});

  @override
  State<ArTestScreen> createState() => _ArTestScreenState();
}

class _ArTestScreenState extends State<ArTestScreen> {
  late final ARService _arService;

  ARTrackingState _trackingState = ARTrackingState.initializing;
  ARPose _currentPose = const ARPose();
  bool _isCheckingARCore = true;
  bool _isCameraPermissionGranted = false;
  bool _isARSupported = true;

  StreamSubscription<ARTrackingState>? _trackingSubscription;
  StreamSubscription<ARPose>? _poseSubscription;

  @override
  void initState() {
    super.initState();
    _arService = ARPlatform.instance.createARService();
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
      if (mounted) {
        setState(() {
          _trackingState = state;
        });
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
    super.dispose();
  }

  ArProblem? get _problem {
    if (_isCheckingARCore) return null;
    if (!_isARSupported) return ArProblem.unsupported;
    return _isCameraPermissionGranted ? null : ArProblem.noCameraPermission;
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Scaffold(
      appBar: AppBar(title: const Text('AR test')),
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
                            more: [('Marker', _currentPose.isMarkerPlaced ? 'Placed' : 'None')],
                          ),
                          problem == null
                              ? _buildGuidance()
                              : ArProblemCard(problem: problem, onRetry: _initializeAR),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _trackingState == ARTrackingState.tracking ? _arService.placeTestMarker : null,
                        icon: const Icon(Icons.add_location_alt_outlined),
                        label: Text(_currentPose.isMarkerPlaced ? 'Move marker here' : 'Place marker'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(onPressed: _restartAR, child: const Text('Reset')),
                  ]),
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
      return _currentPose.isMarkerPlaced
          ? const MessageCard(
              icon: Icons.directions_walk,
              title: 'Walk around the marker',
              text: 'It should stay in the same place on the floor.',
            )
          : const MessageCard(
              icon: Icons.check_circle_outline,
              title: 'AR works on this phone',
              text: 'Place a marker to check that it stays in place.',
            );
    }
    if (_isCheckingARCore || _trackingState == ARTrackingState.initializing) {
      return const MessageCard(
        icon: Icons.threesixty,
        title: 'Move the phone slowly',
        text: 'Point it at the floor so it can find its position.',
      );
    }
    return const MessageCard(
      tone: Tone.attention,
      icon: Icons.motion_photos_paused_outlined,
      title: 'AR has stopped',
      text: 'Point the phone at the floor, or press Reset to start again.',
    );
  }
}
