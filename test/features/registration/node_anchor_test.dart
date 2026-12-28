import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/models/ar_pose.dart';
import 'package:pathlume/models/navigation_node.dart';
import 'package:pathlume/navigation_core/registration_engine.dart';

void main() {
  group('AR Node Anchor Creation Tests', () {
    late RegistrationEngine engine;

    setUp(() {
      engine = RegistrationEngine(minNodeSpacingMeters: 0.8);
      engine.initializeRegistration(buildingId: 'b_anchor', floorId: 'f_anchor');
    });

    test('nodes follow their anchors, and the saved distances with them', () {
      engine.setStartPoint(const ARPose(position: Vector3D()));
      engine.startWalking();
      engine.addNode(position: const Vector3D(z: 2));
      engine.addNode(position: const Vector3D(z: 4));

      engine.moveNodes(const [
        ARPose(position: Vector3D(x: 1)),
        null, // This anchor is not known at the moment.
        ARPose(position: Vector3D(x: 3, z: 2)),
      ]);

      final nodes = engine.capturedNodes;
      expect([for (final n in nodes) (n.position.x, n.position.z)], [(1.0, 0.0), (0.0, 2.0), (3.0, 2.0)]);
      expect(engine.capturedEdges.map((e) => e.distance), [2.24, 3.0]);
      expect(engine.origin!.position.x, 1.0);
    });

    test('TEST 9: Adding Node 1 appends to graph without replacing Node 0', () async {
      const pose0 = ARPose(position: Vector3D(x: 0.0, y: 0.0, z: 0.0));
      const pose1 = ARPose(position: Vector3D(x: 1.2, y: 0.0, z: 0.0));

      engine.setStartPoint(pose0);
      engine.startWalking();
      expect(engine.capturedNodes.length, equals(1));
      expect(engine.capturedNodes.first.type, equals(NodeType.start));

      final res1 = engine.addNode(position: pose1.position);
      expect(res1.success, isTrue);
      expect(engine.capturedNodes.length, equals(2));
      expect(engine.capturedNodes[0].type, equals(NodeType.start));
      expect(engine.capturedNodes[1].type, equals(NodeType.waypoint));
      expect(engine.capturedNodes[0].position.x, equals(0.0));
      expect(engine.capturedNodes[1].position.x, equals(1.2));
    });

    test('Too close ADD NODE does not create duplicate node or anchor', () async {
      const pose0 = ARPose(position: Vector3D(x: 0.0, y: 0.0, z: 0.0));
      const poseTooClose = ARPose(position: Vector3D(x: 0.2, y: 0.0, z: 0.0));

      engine.setStartPoint(pose0);
      engine.startWalking();

      final res = engine.addNode(position: poseTooClose.position);
      expect(res.success, isFalse);
      expect(res.warningMessage, contains('Move at least 0.8 m'));
      expect(engine.capturedNodes.length, equals(1));
    });
  });
}
