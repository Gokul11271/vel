import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/ar_pose.dart';

/// Position and direction of a camera. Heading 0 looks along -Z and grows to the
/// left; a negative pitch looks down.
class CameraPose {
  final double x, y, z, heading, pitch;
  const CameraPose({required this.x, required this.y, required this.z, this.heading = 0, this.pitch = 0});

  Quaternion4D get rotation {
    final ch = cos(heading / 2), sh = sin(heading / 2);
    final cp = cos(pitch / 2), sp = sin(pitch / 2);
    return Quaternion4D(x: ch * sp, y: sh * cp, z: -sh * sp, w: ch * cp);
  }
}

/// A floor of a building, made of 1 m squares, with one poster and two rooms:
///
///         P            poster on the north wall
///         |
///  102 ---+            side corridor to the west
///         |
///         +------ 101  corridor turning to the east
class VirtualWorld extends ChangeNotifier {
  static const double phoneHeight = 1.4;
  static const double _bodyRadius = 0.3;
  static const Vector3D poster = Vector3D(x: 0, y: phoneHeight, z: 0);
  static const Map<String, Vector3D> rooms = {
    'Room 101': Vector3D(x: 9.4, z: 12),
    'Room 102': Vector3D(x: -6.4, z: 6),
  };

  static final Set<(int, int)> cells = {
    for (int z = 0; z < 13; z++)
      for (int x = -1; x < 1; x++) (x, z),
    for (int z = 11; z < 13; z++)
      for (int x = -1; x < 10; x++) (x, z),
    for (int z = 5; z < 7; z++)
      for (int x = -7; x < 1; x++) (x, z),
  };

  CameraPose _camera = _atPoster;
  CameraPose get camera => _camera;

  static const _atPoster = CameraPose(x: 0, y: phoneHeight, z: 0.9);

  /// The QR code hanging on the wall, and the last one the app generated.
  String? posterPayload;
  String? newestPayload;
  bool hangNewCodes = true;

  /// Only one part of the app can use a phone camera at a time.
  Object? _cameraOwner;
  final List<String> problems = [];

  void addProblem(String text) {
    if (problems.isEmpty || problems.last != text) problems.add(text);
    notifyListeners();
  }

  bool acquireCamera(Object owner) {
    if (_cameraOwner != null && !identical(_cameraOwner, owner)) return false;
    _cameraOwner = owner;
    return true;
  }

  void releaseCamera(Object owner) {
    if (identical(_cameraOwner, owner)) _cameraOwner = null;
  }

  bool get isCameraInUse => _cameraOwner != null;

  void codeGenerated(String payload) {
    newestPayload = payload;
    if (hangNewCodes) posterPayload = payload;
    notifyListeners();
  }

  void hangNewestCode() {
    posterPayload = newestPayload;
    notifyListeners();
  }

  CameraPose get cameraAtPoster => _atPoster;

  void standAtPoster() {
    _camera = _atPoster;
    notifyListeners();
  }

  static bool _isFree(double x, double z) {
    for (final dx in [-_bodyRadius, _bodyRadius]) {
      for (final dz in [-_bodyRadius, _bodyRadius]) {
        if (!cells.contains(((x + dx).floor(), (z + dz).floor()))) return false;
      }
    }
    return true;
  }

  /// Walk relative to the view direction. Returns false if a wall is in the way.
  bool walk({double forward = 0, double right = 0}) {
    final s = sin(_camera.heading), c = cos(_camera.heading);
    final dx = -s * forward + c * right;
    final dz = -c * forward - s * right;
    var x = _camera.x, z = _camera.z;
    if (_isFree(x + dx, z)) x += dx;
    if (_isFree(x, z + dz)) z += dz;
    final moved = (x - _camera.x).abs() + (z - _camera.z).abs() > 1e-6;
    _camera = CameraPose(x: x, y: _camera.y, z: z, heading: _camera.heading, pitch: _camera.pitch);
    if (moved) notifyListeners();
    return moved;
  }

  void turn({double left = 0, double up = 0}) {
    _camera = CameraPose(
      x: _camera.x,
      y: _camera.y,
      z: _camera.z,
      heading: atan2(sin(_camera.heading + left), cos(_camera.heading + left)),
      pitch: (_camera.pitch + up).clamp(-1.4, 0.8),
    );
    notifyListeners();
  }

  /// The code on the poster, if a phone camera could read it from here.
  String? get readablePoster {
    final distance = sqrt(pow(_camera.x - poster.x, 2) + pow(_camera.z - poster.z, 2));
    if (posterPayload == null || distance > 2.5) return null;
    final direction = atan2(_camera.x - poster.x, _camera.z - poster.z);
    final offCentre = atan2(sin(direction - _camera.heading), cos(direction - _camera.heading));
    if (offCentre.abs() > 0.35 || _camera.pitch.abs() > 0.4 || direction.abs() > 1.0) return null;
    return posterPayload;
  }

  double distanceToRoom(String name) =>
      rooms[name]!.horizontalDistanceTo(Vector3D(x: _camera.x, z: _camera.z));
}
