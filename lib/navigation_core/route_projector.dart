import 'dart:math';
import '../models/ar_pose.dart';
import '../models/route.dart';
import 'off_route_detector.dart';

enum TurnInstruction {
  straight,
  slightLeft,
  left,
  slightRight,
  right,
  uTurn,
  arriving,
}

extension TurnInstructionX on TurnInstruction {
  String get displayName {
    switch (this) {
      case TurnInstruction.straight:
        return 'Go Straight';
      case TurnInstruction.slightLeft:
        return 'Bear Left';
      case TurnInstruction.left:
        return 'Turn Left';
      case TurnInstruction.slightRight:
        return 'Bear Right';
      case TurnInstruction.right:
        return 'Turn Right';
      case TurnInstruction.uTurn:
        return 'Make a U-Turn';
      case TurnInstruction.arriving:
        return 'Arriving at Destination';
    }
  }
}

class RouteProgress {
  final int currentWaypointIndex;
  final double distanceRemainingMeters;

  /// The next real turn ahead, however far away it is.
  final TurnInstruction currentInstruction;

  /// Walking distance to that turn. Null when there is no turn ahead.
  final double? distanceToTurnMeters;

  const RouteProgress({
    required this.currentWaypointIndex,
    required this.distanceRemainingMeters,
    required this.currentInstruction,
    this.distanceToTurnMeters,
  });
}

class RouteProjector {
  /// Compute current waypoint index, remaining route distance, and turn instruction
  RouteProgress calculateProgress({
    required Vector3D currentFloorPosition,
    required RoutePath activeRoute,
    required int previousWaypointIndex,
    double waypointAcceptanceRadius = 0.75,
  }) {
    if (activeRoute.pathNodes.isEmpty) {
      return const RouteProgress(
        currentWaypointIndex: 0,
        distanceRemainingMeters: 0.0,
        currentInstruction: TurnInstruction.arriving,
      );
    }

    final points = [for (final node in activeRoute.pathNodes) node.position];
    final last = points.length - 1;
    int index = previousWaypointIndex.clamp(0, last);

    // Move on to a later segment when the user is clearly closer to it, so that
    // passing a waypoint wide does not leave progress stuck behind them.
    if (index < last) {
      final base = index;
      double best = OffRouteDetector.horizontalDistanceToSegment(
        currentFloorPosition, points[base], points[base + 1]);
      for (int i = base + 1; i < last && i <= base + _segmentLookAhead; i++) {
        final distance = OffRouteDetector.horizontalDistanceToSegment(
          currentFloorPosition, points[i], points[i + 1]);
        if (distance + _segmentSwitchMarginMeters < best) {
          best = distance;
          index = i;
        }
      }
    }

    // Reaching the end of the current segment also counts as progress.
    if (index < last &&
        currentFloorPosition.horizontalDistanceTo(points[index + 1]) < waypointAcceptanceRadius) {
      index++;
    }

    if (index >= last) {
      return RouteProgress(
        currentWaypointIndex: last,
        distanceRemainingMeters: currentFloorPosition.horizontalDistanceTo(points[last]),
        currentInstruction: TurnInstruction.arriving,
      );
    }

    TurnInstruction instruction = TurnInstruction.straight;
    double? distanceToTurn;
    double distance = currentFloorPosition.horizontalDistanceTo(points[index + 1]);
    for (int i = index + 1; i < last; i++) {
      if (distanceToTurn == null) {
        final before = _distinctPoint(points, i, -1);
        final after = _distinctPoint(points, i, 1);
        if (before != null && after != null) {
          final turn = _calculateTurnAngle(before, points[i], after);
          if (turn != TurnInstruction.straight) {
            instruction = turn;
            distanceToTurn = distance;
          }
        }
      }
      distance += points[i].horizontalDistanceTo(points[i + 1]);
    }

    return RouteProgress(
      currentWaypointIndex: index,
      distanceRemainingMeters: distance,
      currentInstruction: instruction,
      distanceToTurnMeters: distanceToTurn,
    );
  }

  /// Point on the route [meters] ahead of the user, starting on segment [index].
  static Vector3D pointAhead(Vector3D position, RoutePath route, int index, double meters) {
    final points = [for (final node in route.pathNodes) node.position];
    var from = position;
    var left = meters;
    for (int i = index + 1; i < points.length; i++) {
      final length = from.horizontalDistanceTo(points[i]);
      if (length >= left && length > 0) {
        final t = left / length;
        return Vector3D(x: from.x + (points[i].x - from.x) * t, z: from.z + (points[i].z - from.z) * t);
      }
      left -= length;
      from = points[i];
    }
    return points.last;
  }

  /// The closest point of the route, for someone who has left it.
  static Vector3D nearestPoint(Vector3D position, RoutePath route) {
    final points = [for (final node in route.pathNodes) node.position];
    var nearest = points.first;
    for (int i = 0; i + 1 < points.length; i++) {
      final candidate = OffRouteDetector.nearestPointOnSegment(position, points[i], points[i + 1]);
      if (position.horizontalDistanceTo(candidate) < position.horizontalDistanceTo(nearest)) nearest = candidate;
    }
    return nearest;
  }

  static const int _segmentLookAhead = 3;
  static const double _segmentSwitchMarginMeters = 0.1;

  /// Nearest point before/after [index] far enough away to give a direction;
  /// almost coincident waypoints would otherwise produce random turns.
  static Vector3D? _distinctPoint(List<Vector3D> points, int index, int step) {
    for (int i = index + step; i >= 0 && i < points.length; i += step) {
      if (points[i].horizontalDistanceTo(points[index]) >= 0.3) return points[i];
    }
    return null;
  }

  /// Classifies turn angle between vector P1->P2 and P2->P3
  static TurnInstruction _calculateTurnAngle(Vector3D p1, Vector3D p2, Vector3D p3) {
    final v1x = p2.x - p1.x;
    final v1z = p2.z - p1.z;
    final v2x = p3.x - p2.x;
    final v2z = p3.z - p2.z;

    final angle1 = atan2(v1z, v1x);
    final angle2 = atan2(v2z, v2x);

    double delta = (angle2 - angle1) * (180.0 / pi);
    while (delta > 180.0) {
      delta -= 360.0;
    }
    while (delta < -180.0) {
      delta += 360.0;
    }

    if (delta.abs() < 20.0) {
      return TurnInstruction.straight;
    } else if (delta >= 20.0 && delta < 60.0) {
      return TurnInstruction.slightRight;
    } else if (delta >= 60.0 && delta < 120.0) {
      return TurnInstruction.right;
    } else if (delta <= -20.0 && delta > -60.0) {
      return TurnInstruction.slightLeft;
    } else if (delta <= -60.0 && delta > -120.0) {
      return TurnInstruction.left;
    } else {
      return TurnInstruction.uTurn;
    }
  }
}
