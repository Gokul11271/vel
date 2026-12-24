import 'dart:math';
import 'ar_tracking_state.dart';

/// Nested maps from a platform channel arrive as `Map<Object?, Object?>`, so a
/// direct cast to `Map<String, dynamic>` throws on a real device.
Map<String, dynamic>? _asJsonMap(Object? value) =>
    value is Map ? value.map((k, v) => MapEntry(k.toString(), v)) : null;

class Vector3D {
  final double x;
  final double y;
  final double z;

  const Vector3D({this.x = 0.0, this.y = 0.0, this.z = 0.0});

  double distanceTo(Vector3D other) {
    final dx = x - other.x;
    final dy = y - other.y;
    final dz = z - other.z;
    return sqrt(dx * dx + dy * dy + dz * dz);
  }

  /// Distance on the floor plane. Mapped points are recorded at phone height,
  /// so height differences say nothing about how far there is to walk.
  double horizontalDistanceTo(Vector3D other) {
    final dx = x - other.x;
    final dz = z - other.z;
    return sqrt(dx * dx + dz * dz);
  }

  bool get isFinite => x.isFinite && y.isFinite && z.isFinite;

  Map<String, dynamic> toJson() => {'x': x, 'y': y, 'z': z};

  factory Vector3D.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const Vector3D();
    return Vector3D(
      x: (json['x'] as num?)?.toDouble() ?? 0.0,
      y: (json['y'] as num?)?.toDouble() ?? 0.0,
      z: (json['z'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class Quaternion4D {
  final double x;
  final double y;
  final double z;
  final double w;

  const Quaternion4D({this.x = 0.0, this.y = 0.0, this.z = 0.0, this.w = 1.0});

  bool get isFinite => x.isFinite && y.isFinite && z.isFinite && w.isFinite;

  factory Quaternion4D.fromHeading(double radians) =>
      Quaternion4D(y: sin(radians / 2), w: cos(radians / 2));

  /// Rotation about the vertical axis of the direction the camera looks in
  /// (local -Z), ignoring pitch and roll. Null when the camera points so far up
  /// or down that its compass direction is unreliable.
  double? get headingRadians {
    final backX = 2 * (x * z + w * y);
    final backZ = 1 - 2 * (x * x + y * y);
    if (!isFinite || sqrt(backX * backX + backZ * backZ) < 0.5) return null;
    return atan2(backX, backZ);
  }

  Map<String, dynamic> toJson() => {'x': x, 'y': y, 'z': z, 'w': w};

  factory Quaternion4D.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const Quaternion4D();
    return Quaternion4D(
      x: (json['x'] as num?)?.toDouble() ?? 0.0,
      y: (json['y'] as num?)?.toDouble() ?? 0.0,
      z: (json['z'] as num?)?.toDouble() ?? 0.0,
      w: (json['w'] as num?)?.toDouble() ?? 1.0,
    );
  }
}

class ARPose {
  final Vector3D position;
  final Quaternion4D rotation;
  final ARTrackingState trackingState;
  final int timestamp;
  final bool isMarkerPlaced;

  const ARPose({
    this.position = const Vector3D(),
    this.rotation = const Quaternion4D(),
    this.trackingState = ARTrackingState.initializing,
    this.timestamp = 0,
    this.isMarkerPlaced = false,
  });

  bool get isValid {
    return trackingState == ARTrackingState.tracking &&
        position.x.isFinite &&
        position.y.isFinite &&
        position.z.isFinite &&
        rotation.x.isFinite &&
        rotation.y.isFinite &&
        rotation.z.isFinite &&
        rotation.w.isFinite;
  }

  int get ageMs {
    if (timestamp == 0) return 999999;
    final age = DateTime.now().millisecondsSinceEpoch - timestamp;
    return age < 0 ? 0 : age;
  }

  bool isFresh({int maxAgeMs = 500}) {
    if (!isValid) return false;
    if (timestamp == 0) return false;
    return ageMs <= maxAgeMs;
  }

  Map<String, dynamic> toJson() => {
        'position': position.toJson(),
        'rotation': rotation.toJson(),
        'trackingState': trackingState.displayName,
        'timestamp': timestamp,
        'isMarkerPlaced': isMarkerPlaced,
      };

  factory ARPose.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ARPose();
    return ARPose(
      position: Vector3D.fromJson(_asJsonMap(json['position'])),
      rotation: Quaternion4D.fromJson(_asJsonMap(json['rotation'])),
      trackingState: ARTrackingStateX.fromString(json['trackingState'] as String?),
      timestamp: DateTime.now().millisecondsSinceEpoch,
      isMarkerPlaced: json['isMarkerPlaced'] as bool? ?? false,
    );
  }
}
