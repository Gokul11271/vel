import '../../models/ar_pose.dart';
import '../../models/coordinate_transform.dart';

/// Keeps the map in place on the real floor while AR corrects its coordinates.
///
/// The visitor leaves invisible anchors behind. Each one remembers which point of
/// the map it stands for, so the map is always placed by an anchor nearby.
class Trail {
  /// Google advises to keep objects within 8 m of their anchor.
  static const double spacingMeters = 3.0;

  final Map<int, ({Vector3D floor, double heading, CoordinateTransform transform})> _marks = {};

  bool get isEmpty => _marks.isEmpty;

  void clear() => _marks.clear();

  /// Remembers an anchor at [pose], placed while [transform] was right.
  void add(int id, ARPose pose, CoordinateTransform transform) {
    final heading = pose.rotation.headingRadians;
    final mapHeading = transform.rotation.headingRadians;
    if (heading == null || mapHeading == null) return;
    _marks[id] = (
      floor: transform.transformARToFloor(pose.position),
      heading: heading - mapHeading,
      transform: transform,
    );
  }

  /// Takes over where the anchors are now.
  void update(Map<int, ARPose> poses) {
    for (final id in _marks.keys.toList()) {
      final mark = _marks[id]!;
      final pose = poses[id];
      final heading = pose?.rotation.headingRadians;
      if (pose == null || heading == null) continue;
      if (mark.transform.transformFloorToAR(mark.floor).distanceTo(pose.position) < 0.001 &&
          (heading - mark.heading - mark.transform.rotation.headingRadians!).abs() < 0.0001) {
        continue;
      }
      final rotation = Quaternion4D.fromHeading(heading - mark.heading);
      final turned = CoordinateTransform(rotation: rotation, createdAt: 0).transformFloorToAR(mark.floor);
      _marks[id] = (
        floor: mark.floor,
        heading: mark.heading,
        transform: CoordinateTransform(
          rotation: rotation,
          translation: Vector3D(
            x: pose.position.x - turned.x,
            y: pose.position.y - turned.y,
            z: pose.position.z - turned.z,
          ),
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
  }

  /// The placement of the map around a point of the map.
  CoordinateTransform? near(Vector3D floorPoint) => _nearest((m) => m.floor.horizontalDistanceTo(floorPoint));

  /// The placement of the map around a point in AR coordinates.
  CoordinateTransform? nearAR(Vector3D point) =>
      _nearest((m) => m.transform.transformFloorToAR(m.floor).horizontalDistanceTo(point));

  bool needsAnchorAt(Vector3D point) => !_marks.values
      .any((m) => m.transform.transformFloorToAR(m.floor).horizontalDistanceTo(point) < spacingMeters);

  CoordinateTransform? _nearest(
      double Function(({Vector3D floor, double heading, CoordinateTransform transform})) distance) {
    CoordinateTransform? best;
    var bestDistance = double.infinity;
    for (final mark in _marks.values) {
      final d = distance(mark);
      if (d < bestDistance) {
        bestDistance = d;
        best = mark.transform;
      }
    }
    return best;
  }
}
