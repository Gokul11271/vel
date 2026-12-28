import 'dart:async';
import 'package:flutter/services.dart';
import '../core/platform/ar_channel.dart';
import '../core/platform/camera_lease.dart';
import '../models/ar_pose.dart';
import '../models/ar_tracking_state.dart';
import 'ar_service.dart';

/// Talks to the one native AR session. Only the service that holds the
/// [CameraLease] can change that session or receives its positions, so a screen
/// that is closing cannot disturb the one that is opening.
class AndroidARService implements ARService {
  final StreamController<ARTrackingState> _trackingStateController =
      StreamController<ARTrackingState>.broadcast();
  final StreamController<ARPose> _poseController =
      StreamController<ARPose>.broadcast();

  final CameraLease _lease = CameraLease.instance;
  final CameraUser _camera = CameraUser();
  StreamSubscription<dynamic>? _eventSubscription;
  bool _hasSession = false;
  bool _isDisposed = false;

  /// Android gives the camera back a moment after the QR scanner closed it.
  static const int _openAttempts = 15;
  static const Duration _openRetryDelay = Duration(milliseconds: 200);

  Future<bool> _call(String method, [Object? arguments]) async {
    try {
      return await ARChannel.methodChannel.invokeMethod<bool>(method, arguments) ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// For calls that change the session.
  Future<bool> _callOnSession(String method, [Object? arguments]) async =>
      _hasSession && _lease.isWantedBy(_camera) && await _call(method, arguments);

  @override
  Future<bool> isARSupported() => _call('checkARAvailability');

  @override
  Future<bool> checkCameraPermission() => _call('checkCameraPermission');

  @override
  Future<bool> requestCameraPermission() => _call('requestCameraPermission');

  @override
  Future<bool> startARSession() async {
    if (_isDisposed) return false;
    return _lease.acquire(_camera, open: _open, close: _close);
  }

  Future<bool> _open() async {
    for (int attempt = 1; ; attempt++) {
      try {
        _hasSession = await ARChannel.methodChannel.invokeMethod<bool>('startARSession') ?? false;
        break;
      } on PlatformException catch (e) {
        final canRetry = e.code == 'CAMERA_BUSY' && attempt < _openAttempts && _lease.isWantedBy(_camera);
        if (!canRetry) return false;
        await Future<void>.delayed(_openRetryDelay);
      }
    }
    if (_hasSession) {
      _eventSubscription = ARChannel.events.listen(_onEvent, onError: (_) => _addState(ARTrackingState.error));
    }
    return _hasSession;
  }

  Future<void> _close() async {
    _hasSession = false;
    _anchorPoses = const {};
    _isFloorFound = false;
    _trackingProblem = TrackingProblem.none;
    unawaited(_eventSubscription?.cancel());
    _eventSubscription = null;
    await _call('stopARSession');
  }

  void _onEvent(dynamic event) {
    if (event is! Map || !_lease.isWantedBy(_camera)) return;
    // Before the pose: whoever receives it needs the anchors of the same moment.
    if (event['anchors'] case final List<Object?> anchors) {
      _anchorPoses = {for (final json in anchors.cast<Map<Object?, Object?>>()) _anchor(json).id: _anchor(json).pose};
    }
    _trackingProblem = TrackingProblem.fromString(event['trackingProblem'] as String?);
    _isFloorFound = event['isFloorFound'] as bool? ?? true;
    if (event.containsKey('trackingState')) {
      _addState(ARTrackingStateX.fromString(event['trackingState'] as String?));
    }
    if (event.containsKey('pose') && !_isDisposed) {
      _poseController.add(ARPose.fromJson(Map<String, dynamic>.from(event['pose'] as Map)));
    }
  }

  void _addState(ARTrackingState state) {
    if (!_isDisposed) _trackingStateController.add(state);
  }

  @override
  Future<bool> pauseARSession() => _callOnSession('pauseARSession');

  @override
  Future<bool> stopARSession() async {
    await _lease.release(_camera);
    return true;
  }

  @override
  Future<bool> resetARSession() async {
    unawaited(stopARSession());
    return startARSession();
  }

  @override
  Future<bool> placeTestMarker() => _callOnSession('placeTestMarker');

  @override
  Future<PlacedAnchor?> addAnchor({bool isVisible = true}) async {
    if (!_hasSession || !_lease.isWantedBy(_camera)) return null;
    try {
      final result = await ARChannel.methodChannel.invokeMethod<Object?>('addAnchor', {'isVisible': isVisible});
      return result is Map ? _anchor(result) : null;
    } on PlatformException {
      return null;
    }
  }

  static PlacedAnchor _anchor(Map<Object?, Object?> json) => (
        id: json['id']! as int,
        pose: ARPose.fromJson({
          'position': json['position'],
          'rotation': json['rotation'],
          'trackingState': ARTrackingState.tracking.displayName,
        }),
      );

  @override
  Future<void> removeAnchor(int id) => _callOnSession('removeAnchor', {'id': id});

  Map<int, ARPose> _anchorPoses = const {};
  @override
  Map<int, ARPose> get anchorPoses => _anchorPoses;

  TrackingProblem _trackingProblem = TrackingProblem.none;
  @override
  TrackingProblem get trackingProblem => _trackingProblem;

  bool _isFloorFound = false;
  @override
  bool get isFloorFound => _isFloorFound;

  @override
  Future<bool> clearNodeAnchors() => _callOnSession('clearNodeAnchors');

  @override
  Future<bool> updateNavigationRoute(List<Vector3D> routePoints, Vector3D destinationPoint, {bool showAll = false}) {
    Map<String, double> json(Vector3D p) => {'x': p.x, 'y': p.y, 'z': p.z};
    return _callOnSession('updateNavigationRoute', {
      'points': routePoints.map(json).toList(),
      'destination': json(destinationPoint),
      'showAll': showAll,
    });
  }

  @override
  Future<bool> clearNavigationRoute() => _callOnSession('clearNavigationRoute');

  @override
  Future<Map<String, dynamic>> getCameraDiagnostics() async {
    try {
      final result = await ARChannel.methodChannel.invokeMethod<Map<dynamic, dynamic>>('getCameraDiagnostics');
      return result?.cast<String, dynamic>() ?? {};
    } on PlatformException {
      return {};
    }
  }

  @override
  Stream<ARTrackingState> get trackingStateStream => _trackingStateController.stream;

  @override
  Stream<ARPose> get poseStream => _poseController.stream;

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    unawaited(stopARSession());
    _trackingStateController.close();
    _poseController.close();
  }
}
