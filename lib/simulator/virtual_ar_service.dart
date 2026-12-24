import 'dart:async';
import 'dart:math';
import '../core/platform/camera_lease.dart';
import '../models/ar_pose.dart';
import '../models/ar_tracking_state.dart';
import '../services/ar_service.dart';
import 'virtual_world.dart';

/// Imperfections of real AR tracking that can be switched on.
class TrackingConditions {
  /// The camera is covered or sees only a blank wall.
  bool blocked = false;

  /// Direction error that builds up while walking, in degrees per metre.
  double driftDegreesPerMeter = 0;
}

/// Stands in for ARCore. Like ARCore it starts every session with its own
/// origin and direction, needs a moment before it tracks, and only ever tells
/// the app about its own coordinates.
class VirtualARService implements ARService {
  VirtualARService(this.world, this.conditions);

  final VirtualWorld world;
  final TrackingConditions conditions;

  final _states = StreamController<ARTrackingState>.broadcast();
  final _poses = StreamController<ARPose>.broadcast();
  Timer? _timer;
  int _ticks = 0;

  CameraPose? _lastTrue;
  double _x = 0, _z = 0, _headingOffset = 0;

  List<Vector3D> anchors = [];
  List<Vector3D> route = [];
  Vector3D? destination;

  bool get isRunning => _timer != null;

  ARTrackingState get trackingState {
    if (!isRunning) return ARTrackingState.stopped;
    if (_ticks < 5) return ARTrackingState.initializing;
    return conditions.blocked ? ARTrackingState.paused : ARTrackingState.tracking;
  }

  /// Where ARCore believes the camera is, in its own coordinates.
  CameraPose get arCamera {
    _follow();
    final c = world.camera;
    return CameraPose(x: _x, y: 0, z: _z, heading: c.heading + _headingOffset, pitch: c.pitch);
  }

  void _follow() {
    final now = world.camera;
    final last = _lastTrue;
    if (last == null) return;
    final dx = now.x - last.x, dz = now.z - last.z;
    _headingOffset += sqrt(dx * dx + dz * dz) * conditions.driftDegreesPerMeter * pi / 180;
    final s = sin(_headingOffset), c = cos(_headingOffset);
    _x += c * dx + s * dz;
    _z += -s * dx + c * dz;
    _lastTrue = now;
  }

  void _emit() {
    if (_isDisposed) return;
    _ticks++;
    final state = trackingState;
    final camera = arCamera;
    _states.add(state);
    _poses.add(ARPose(
      position: Vector3D(x: camera.x, y: camera.y, z: camera.z),
      rotation: camera.rotation,
      trackingState: state,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      isMarkerPlaced: anchors.isNotEmpty,
    ));
  }

  @override
  Future<bool> startARSession() async =>
      !_isDisposed && await CameraLease.instance.acquire(_camera, open: _open, close: _close);

  final CameraUser _camera = CameraUser();
  bool _isDisposed = false;

  Future<bool> _open() async {
    if (!world.acquireCamera(this)) {
      world.addProblem('AR could not start: another screen still holds the camera.');
      return false;
    }
    world.addListener(_follow);
    _lastTrue = world.camera;
    _x = 0;
    _z = 0;
    _headingOffset = -world.camera.heading; // ARCore's -Z is where the phone first looked.
    _ticks = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _emit());
    return true;
  }

  @override
  Future<bool> pauseARSession() => stopARSession();

  @override
  Future<bool> stopARSession() async {
    await CameraLease.instance.release(_camera);
    return true;
  }

  Future<void> _close() async {
    _timer?.cancel();
    _timer = null;
    world.removeListener(_follow);
    world.releaseCamera(this);
    anchors = [];
    route = [];
    destination = null;
    if (!_states.isClosed) _states.add(ARTrackingState.stopped);
  }

  @override
  Future<bool> addNodeAnchor(double x, double y, double z) async {
    if (!isRunning) return false;
    anchors = [...anchors, Vector3D(x: x, y: y, z: z)];
    return true;
  }

  @override
  Future<bool> placeTestMarker() {
    final c = arCamera;
    return addNodeAnchor(c.x - sin(c.heading) * 0.5, c.y, c.z - cos(c.heading) * 0.5);
  }

  @override
  Future<bool> clearNodeAnchors() async {
    anchors = [];
    return true;
  }

  @override
  Future<bool> resetARSession() async {
    unawaited(stopARSession());
    return startARSession();
  }

  @override
  Future<bool> updateNavigationRoute(List<Vector3D> routePoints, Vector3D destinationPoint) async {
    route = List.of(routePoints);
    destination = destinationPoint;
    return true;
  }

  @override
  Future<bool> clearNavigationRoute() async {
    route = [];
    destination = null;
    return true;
  }

  @override
  Future<bool> isARSupported() async => true;
  @override
  Future<bool> checkCameraPermission() async => true;
  @override
  Future<bool> requestCameraPermission() async => true;

  @override
  Future<Map<String, dynamic>> getCameraDiagnostics() async =>
      {'trackingState': trackingState.displayName, 'anchorCount': anchors.length, 'focusMode': 'SIMULATED'};

  @override
  Stream<ARTrackingState> get trackingStateStream => _states.stream;
  @override
  Stream<ARPose> get poseStream => _poses.stream;

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(stopARSession());
    _states.close();
    _poses.close();
  }
}
