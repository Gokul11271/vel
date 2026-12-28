import 'dart:async';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/models/ar_pose.dart';
import 'package:pathlume/models/ar_tracking_state.dart';
import 'package:pathlume/models/building.dart';
import 'package:pathlume/models/destination.dart';
import 'package:pathlume/models/floor.dart';
import 'package:pathlume/models/floor_origin.dart';
import 'package:pathlume/models/localization_state.dart';
import 'package:pathlume/models/navigation_edge.dart';
import 'package:pathlume/models/navigation_node.dart';
import 'package:pathlume/models/navigation_session.dart';
import 'package:pathlume/models/qr_payload.dart';
import 'package:pathlume/models/route.dart';
import 'package:pathlume/navigation_core/route_projector.dart';
import 'package:pathlume/services/localization/coordinate_alignment_engine.dart';
import 'package:pathlume/services/localization/localization_service.dart';
import 'package:pathlume/services/navigation/navigation_service.dart';
import 'package:pathlume/services/qr/qr_localization_provider.dart';
import 'package:pathlume/services/repositories/local_building_repository.dart';
import 'package:pathlume/services/simulated_ar_service.dart';

Quaternion4D _multiply(Quaternion4D a, Quaternion4D b) => Quaternion4D(
      x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
      y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
      z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
      w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
    );

double _rad(double degrees) => degrees * pi / 180;

/// Camera orientation: heading, then pitch, then roll.
Quaternion4D _camera(double heading, {double pitch = 0, double roll = 0}) => _multiply(
      _multiply(
        Quaternion4D.fromHeading(_rad(heading)),
        Quaternion4D(x: sin(_rad(pitch) / 2), w: cos(_rad(pitch) / 2)),
      ),
      Quaternion4D(z: sin(_rad(roll) / 2), w: cos(_rad(roll) / 2)),
    );

FloorOrigin _origin({Vector3D position = const Vector3D(), Quaternion4D rotation = const Quaternion4D()}) =>
    FloorOrigin(
      originId: 'o',
      floorId: 'f',
      position: position,
      rotation: rotation,
      qrCodePayload: '',
      createdAt: DateTime(2026),
    );

/// Behaves like the phone: no poses until the test sends them.
class _FakeAR extends SimulatedARService {
  final poses = StreamController<ARPose>.broadcast(sync: true);
  final states = StreamController<ARTrackingState>.broadcast(sync: true);
  List<Vector3D> route = [];
  int routeUpdates = 0;
  bool canStart = true;

  @override
  Stream<ARPose> get poseStream => poses.stream;
  @override
  Stream<ARTrackingState> get trackingStateStream => states.stream;
  @override
  Future<bool> startARSession() async => canStart;
  @override
  Future<bool> updateNavigationRoute(List<Vector3D> routePoints, Vector3D destinationPoint, {bool showAll = false}) async {
    route = routePoints;
    routeUpdates++;
    return true;
  }

  @override
  Future<bool> clearNavigationRoute() async {
    route = [];
    return true;
  }

  void send(double x, double z, {Quaternion4D rotation = const Quaternion4D()}) {
    states.add(ARTrackingState.tracking);
    poses.add(ARPose(
      position: Vector3D(x: x, y: 0.1, z: z),
      rotation: rotation,
      trackingState: ARTrackingState.tracking,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  void interrupt(ARTrackingState state) {
    states.add(state);
    poses.add(ARPose(trackingState: state));
  }
}

RoutePath _route(List<Vector3D> points) => RoutePath(
      routeId: 'r',
      startNodeId: 'n0',
      destinationNodeId: 'n${points.length - 1}',
      pathNodes: [
        for (int i = 0; i < points.length; i++)
          NavigationNode(nodeId: 'n$i', floorId: 'f', type: NodeType.waypoint, position: points[i], name: 'n$i'),
      ],
      totalDistance: 0,
    );

void main() {
  test('A pose parses from nested platform-channel maps', () {
    final event = <Object?, Object?>{
      'position': <Object?, Object?>{'x': 1.5, 'y': 0.2, 'z': -3.0},
      'rotation': <Object?, Object?>{'x': 0.0, 'y': 1.0, 'z': 0.0, 'w': 0.0},
      'trackingState': 'TRACKING',
    };
    final pose = ARPose.fromJson(Map<String, dynamic>.from(event));
    expect(pose.position.z, -3.0);
    expect(pose.rotation.y, 1.0);
    expect(pose.isValid, isTrue);
  });

  group('Heading', () {
    test('ignores pitch and roll', () {
      for (final heading in [-170.0, -90.0, 0.0, 35.0, 90.0, 179.0]) {
        for (final roll in [0.0, 90.0, -90.0]) {
          final result = _camera(heading, pitch: -25, roll: roll).headingRadians!;
          expect(result, closeTo(_rad(heading), 1e-6), reason: 'heading $heading roll $roll');
        }
      }
    });

    test('is unavailable when the phone points at the floor', () {
      expect(_camera(40, pitch: -85).headingRadians, isNull);
    });
  });

  group('Alignment', () {
    test('The path stays in front of the visitor whichever way ARCore started', () {
      // The mapper faced heading 30 at the poster and walked 5 m to the right of it.
      final mapped = _camera(30, pitch: -10);
      const start = Vector3D(x: 2, y: 1.4, z: -1);
      final node = Vector3D(x: 2 + 5 * cos(_rad(30)), y: 1.4, z: -1 - 5 * sin(_rad(30)));

      for (final heading in [0.0, 90.0, 180.0, -90.0, 47.0]) {
        final transform = CoordinateAlignmentEngine().computeAlignmentTransform(
          registeredOrigin: _origin(position: start, rotation: mapped),
          currentARWorldPose: ARPose(
            position: const Vector3D(x: 7, y: 0.1, z: 3),
            rotation: _camera(heading, pitch: 15, roll: 5),
            trackingState: ARTrackingState.tracking,
          ),
        )!;
        final result = transform.transformFloorToAR(node);
        expect(result.x, closeTo(7 + 5 * cos(_rad(heading)), 1e-6));
        expect(result.y, closeTo(0.1, 1e-6));
        expect(result.z, closeTo(3 - 5 * sin(_rad(heading)), 1e-6));
      }
    });
  });

  group('RouteProjector', () {
    final corner = _route(const [
      Vector3D(),
      Vector3D(z: -4),
      Vector3D(z: -8),
      Vector3D(x: 4, z: -8),
      Vector3D(x: 8, z: -8),
    ]);

    test('announces the next real turn and its distance', () {
      final progress = RouteProjector().calculateProgress(
        currentFloorPosition: const Vector3D(z: -1),
        activeRoute: corner,
        previousWaypointIndex: 0,
      );
      expect(progress.currentInstruction, TurnInstruction.right);
      expect(progress.distanceToTurnMeters, closeTo(7, 1e-9));
      expect(progress.distanceRemainingMeters, closeTo(15, 1e-9));
    });

    test('advances when the user passes a waypoint 1.2 m wide', () {
      final progress = RouteProjector().calculateProgress(
        currentFloorPosition: const Vector3D(x: 1.2, z: -5.5),
        activeRoute: corner,
        previousWaypointIndex: 0,
      );
      expect(progress.currentWaypointIndex, 1);
    });

    test('ignores phone height', () {
      final progress = RouteProjector().calculateProgress(
        currentFloorPosition: const Vector3D(x: 8, y: 1.5, z: -8),
        activeRoute: corner,
        previousWaypointIndex: 3,
      );
      expect(progress.currentInstruction, TurnInstruction.arriving);
      expect(progress.distanceRemainingMeters, 0);
    });
  });

  group('Visitor journey', () {
    late _FakeAR ar;
    late AndroidQRLocalizationProvider qr;
    late LocalizationService localization;
    late NavigationService navigation;
    const payload = QRPayload(buildingId: 'b_guide', floorId: 'f', originId: 'o', timestamp: 1);

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));

    setUp(() async {
      ar = _FakeAR();
      qr = AndroidQRLocalizationProvider();
      final repository = LocalBuildingRepository();
      const points = [Vector3D(), Vector3D(z: -4), Vector3D(x: 4, z: -4)];
      await repository.saveBuilding(const Building(buildingId: 'b_guide', name: 'Guide'));
      await repository.saveFloor(Floor(
        floorId: 'f',
        buildingId: 'b_guide',
        floorNumber: 0,
        name: 'Ground',
        origin: _origin(),
        nodes: [
          for (int i = 0; i < 3; i++)
            NavigationNode(
              nodeId: 'n$i',
              floorId: 'f',
              type: i == 0 ? NodeType.start : (i == 2 ? NodeType.destination : NodeType.waypoint),
              position: points[i],
              name: 'n$i',
              sequence: i,
            ),
        ],
        edges: const [
          NavigationEdge(edgeId: 'e0', fromNodeId: 'n0', toNodeId: 'n1', distance: 4),
          NavigationEdge(edgeId: 'e1', fromNodeId: 'n1', toNodeId: 'n2', distance: 4),
        ],
        destinations: const [Destination(destinationId: 'd', nodeId: 'n2', name: 'Lab', category: 'Lab')],
      ));
      localization = LocalizationService(arService: ar, qrProvider: qr, repository: repository);
      navigation = NavigationService(
        localizationService: localization, repository: repository, arService: ar);
    });

    tearDown(() {
      navigation.dispose();
      localization.dispose();
      qr.dispose();
      ar.dispose();
    });

    Future<void> alignAndStart({double x = 0, double z = 0, double heading = 0}) async {
      await localization.startLocalizationSession(buildingId: 'b_guide', floorId: 'f', payload: payload);
      ar.interrupt(ARTrackingState.stopped); // What ARCore reports before its first frame.
      await settle();
      ar.send(x, z, rotation: _camera(heading));
      expect(localization.confirmAlignment(), isTrue);
      await navigation.startNavigation(buildingId: 'b_guide', floorId: 'f', destinationId: 'd');
      await settle();
    }

    test('never guesses a position from the QR text alone', () async {
      await localization.startLocalizationSession(buildingId: 'b_guide', floorId: 'f', payload: payload);
      await settle();
      expect(localization.state, LocalizationState.waitingForQrPose);
      expect(localization.canAlign.value, isFalse);
      expect(localization.confirmAlignment(), isFalse);

      ar.send(0, 0, rotation: _camera(0, pitch: -85));
      expect(localization.canAlign.value, isFalse);
      ar.send(0, 0);
      expect(localization.canAlign.value, isTrue);
      ar.interrupt(ARTrackingState.paused);
      expect(localization.canAlign.value, isFalse);
    });

    test('explains why AR did not start', () async {
      ar.canStart = false;
      await localization.startLocalizationSession(buildingId: 'b_guide', floorId: 'f', payload: payload);
      await settle();
      expect(localization.state, LocalizationState.error);
      expect(localization.errorMessage, isNotNull);
    });

    test('draws the route ahead of the visitor in ARCore coordinates', () async {
      await alignAndStart(x: 10, z: 5, heading: 90); // Facing -X.
      expect(ar.route, hasLength(3));
      expect(ar.route[0].x, closeTo(10, 1e-6));
      expect(ar.route[1].x, closeTo(6, 1e-6));
      expect(ar.route[1].z, closeTo(5, 1e-6));
      expect(ar.route[2].z, closeTo(1, 1e-6)); // Turned right.
    });

    test('recovers after tracking is lost', () async {
      await alignAndStart();
      ar.interrupt(ARTrackingState.paused);
      await settle();
      expect(localization.state, LocalizationState.lost);
      expect(navigation.navigationState, NavigationState.relocalizing);

      ar.send(0, -1);
      await settle();
      expect(localization.state, LocalizationState.tracking);
      expect(navigation.navigationState, NavigationState.navigating);
      expect(navigation.activeRoute, isNotNull);
    });

    test('re-aligning removes the old arrows and draws new ones', () async {
      await alignAndStart();
      await localization.requestRelocalization();
      await settle();
      expect(localization.state, LocalizationState.waitingForQrPose);
      expect(ar.route, isEmpty);

      ar.send(20, 20);
      expect(localization.confirmAlignment(), isTrue);
      await settle();
      expect(ar.route.first.x, closeTo(20, 1e-6));
      expect(navigation.navigationState, NavigationState.navigating);
    });

    test('stays off route until the visitor returns', () async {
      await alignAndStart();
      for (int i = 0; i < 15; i++) {
        ar.send(-6, -2);
        await settle();
      }
      expect(navigation.navigationState, NavigationState.offRoute);
      for (int i = 0; i < 15; i++) {
        ar.send(0, -2);
        await settle();
      }
      expect(navigation.navigationState, NavigationState.navigating);
    });

    test('arrival stays on screen while poses keep coming', () async {
      await alignAndStart();
      for (double d = 0; d <= 4; d += 0.5) {
        ar.send(0, -d);
        await settle();
      }
      for (double d = 0; d <= 4; d += 0.5) {
        ar.send(d, -4);
        await settle();
      }
      for (int i = 0; i < 10; i++) {
        ar.send(4, -4);
        await settle();
      }
      expect(navigation.navigationState, NavigationState.arrived);
      expect(navigation.currentSession?.navigationState, NavigationState.arrived);
    });
  });
}
