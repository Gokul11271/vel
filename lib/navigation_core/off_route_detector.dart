import '../models/ar_pose.dart';
import '../models/route.dart';

class OffRouteDetector {
  int _consecutiveOffRouteCount = 0;
  bool _currentlyOffRoute = false;

  bool get currentlyOffRoute => _currentlyOffRoute;

  /// Evaluates off-route status with dual-threshold hysteresis
  bool isOffRoute({
    required Vector3D currentFloorPosition,
    required RoutePath activeRoute,
    double thresholdMeters = 3.0,
    double enterThresholdMeters = 3.0,
    double exitThresholdMeters = 1.5,
    int persistenceCount = 3,
  }) {
    if (activeRoute.pathNodes.isEmpty) return false;

    final enterDist = enterThresholdMeters > 0 ? enterThresholdMeters : thresholdMeters;
    final exitDist = exitThresholdMeters > 0 ? exitThresholdMeters : (enterDist * 0.5);

    double minDistance = double.infinity;

    if (activeRoute.pathNodes.length == 1) {
      minDistance = currentFloorPosition.horizontalDistanceTo(activeRoute.pathNodes.first.position);
    } else {
      for (int i = 0; i < activeRoute.pathNodes.length - 1; i++) {
        final a = activeRoute.pathNodes[i].position;
        final b = activeRoute.pathNodes[i + 1].position;
        final dist = horizontalDistanceToSegment(currentFloorPosition, a, b);
        if (dist < minDistance) {
          minDistance = dist;
        }
      }
    }

    if (_currentlyOffRoute) {
      // Hysteresis exit: user must return within exitDist to be considered back on-route
      if (minDistance <= exitDist) {
        _consecutiveOffRouteCount = 0;
        _currentlyOffRoute = false;
        return false;
      }
      return true;
    } else {
      // Hysteresis enter: user must exceed enterDist for persistenceCount frames
      if (minDistance > enterDist) {
        _consecutiveOffRouteCount++;
        if (_consecutiveOffRouteCount >= persistenceCount) {
          _currentlyOffRoute = true;
          return true;
        }
      } else {
        _consecutiveOffRouteCount = 0;
      }
      return false;
    }
  }

  void reset() {
    _consecutiveOffRouteCount = 0;
    _currentlyOffRoute = false;
  }

  /// Horizontal distance from point P to line segment AB
  static double horizontalDistanceToSegment(Vector3D p, Vector3D a, Vector3D b) =>
      p.horizontalDistanceTo(nearestPointOnSegment(p, a, b));

  /// The point of segment AB that is closest to P, on the floor (y is 0).
  static Vector3D nearestPointOnSegment(Vector3D p, Vector3D a, Vector3D b) {
    final abX = b.x - a.x;
    final abZ = b.z - a.z;
    final abLenSq = abX * abX + abZ * abZ;
    if (abLenSq == 0.0) return Vector3D(x: a.x, z: a.z);

    final t = (((p.x - a.x) * abX + (p.z - a.z) * abZ) / abLenSq).clamp(0.0, 1.0);
    return Vector3D(x: a.x + t * abX, z: a.z + t * abZ);
  }
}
