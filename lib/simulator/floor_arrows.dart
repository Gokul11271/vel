import 'dart:math';
import '../models/ar_pose.dart';

/// Same rules as RouteLayout.kt, which draws the arrows on the phone. Keep both
/// in step: the simulator tests repeat the checks in FloorGeometryTest.kt.
class FloorArrow {
  final double x, z;

  /// Rotation about the vertical axis for an arrow that points along +Z.
  final double yaw;
  const FloorArrow(this.x, this.z, this.yaw);

  static const _outline = [(0.0, 0.25), (0.25, -0.25), (0.11, -0.25), (0.0, 0.0), (-0.11, -0.25), (-0.25, -0.25)];

  List<Vector3D> outline(double y) => [
        for (final (px, pz) in _outline)
          Vector3D(x: x + px * cos(yaw) + pz * sin(yaw), y: y, z: z - px * sin(yaw) + pz * cos(yaw)),
      ];

  /// The arrows to show from (x, z), ending shortly after the next corner in both
  /// directions. With [showAll], for mapping, only the distance counts.
  static List<FloorArrow> visible(List<FloorArrow> arrows, double x, double z, {bool showAll = false}) {
    if (arrows.isEmpty) return arrows;
    double distance(FloorArrow a) => sqrt(pow(a.x - x, 2) + pow(a.z - z, 2));
    var nearest = 0;
    for (int i = 1; i < arrows.length; i++) {
      if (distance(arrows[i]) < distance(arrows[nearest])) nearest = i;
    }
    bool isPastCorner(int i) => cos(arrows[i].yaw - arrows[nearest].yaw) < 0.5;
    var next = nearest, previous = nearest;
    while (next < arrows.length && !isPastCorner(next)) {
      next++;
    }
    while (previous >= 0 && !isPastCorner(previous)) {
      previous--;
    }
    return [
      for (final a in showAll ? arrows : arrows.sublist(max(0, previous - 1), min(arrows.length, next + 2)))
        if (distance(a) <= 12) a,
    ];
  }

  static List<FloorArrow> along(List<Vector3D> route) {
    final points = <Vector3D>[];
    for (final p in route) {
      if (points.isEmpty || points.last.horizontalDistanceTo(p) >= 0.02) points.add(p);
    }
    if (points.length < 2) return [];
    final distances = [0.0];
    for (int i = 1; i < points.length; i++) {
      distances.add(distances.last + points[i - 1].horizontalDistanceTo(points[i]));
    }
    final total = distances.last;
    if (total < 0.3) return [];

    Vector3D at(double s) {
      var i = 1;
      while (i < points.length - 1 && distances[i] < s) {
        i++;
      }
      final t = ((s - distances[i - 1]) / (distances[i] - distances[i - 1])).clamp(0.0, 1.0);
      return Vector3D(
        x: points[i - 1].x + (points[i].x - points[i - 1].x) * t,
        z: points[i - 1].z + (points[i].z - points[i - 1].z) * t,
      );
    }

    final result = <FloorArrow>[];
    var s = min(0.6, total / 2);
    do {
      final p = at(s), ahead = at(min(total, s + 0.35)), behind = at(max(0, s - 0.35));
      final from = behind.horizontalDistanceTo(ahead) < 0.05 ? p : behind;
      result.add(FloorArrow(p.x, p.z, atan2(ahead.x - from.x, ahead.z - from.z)));
      s += 0.7;
    } while (s <= total - 0.5);
    return result;
  }
}
