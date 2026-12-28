import '../models/ar_pose.dart';
import '../models/ar_tracking_state.dart';
import '../models/building.dart';
import '../models/floor.dart';
import '../navigation_core/registration_engine.dart';
import 'simulator.dart';

/// Maps the virtual building the way a person would, so that navigation can be
/// tried at once. The code is hung on the virtual wall like any other.
Future<void> loadDemoBuilding(SimulatorRepository repository) async {
  const buildingId = 'demo', floorId = 'demo_ground';
  final engine = RegistrationEngine()..initializeRegistration(buildingId: buildingId, floorId: floorId);
  engine.updateTrackingState(ARTrackingState.initializing);
  engine.updateTrackingState(ARTrackingState.tracking);
  engine.setStartPoint(const ARPose(trackingState: ARTrackingState.tracking));
  engine.startWalking();

  // Metres from the start point, which is 0.9 m in front of the poster.
  void walk(List<(double, double)> points) {
    for (final (x, z) in points) {
      engine.addNode(position: Vector3D(x: x, z: z - 0.9));
    }
  }

  void room(String name) =>
      engine.markDestination(position: engine.capturedNodes.last.position, name: name, category: 'Room');

  walk([(0, 3), (0, 6), (-3, 6), (-6.4, 6)]);
  room('Room 102');
  walk([(-3, 6), (0, 6), (0, 9), (0, 12), (3, 12), (6, 12), (9.4, 12)]);
  room('Room 101');
  engine.finishAndProcessGraph();

  await repository.saveBuilding(const Building(buildingId: buildingId, name: 'Demo building'));
  await repository.saveFloor(Floor(
    floorId: floorId,
    buildingId: buildingId,
    floorNumber: 0,
    name: 'Ground floor',
    origin: engine.origin,
    nodes: engine.capturedNodes,
    edges: engine.capturedEdges,
    destinations: engine.capturedDestinations,
    registrationStatus: 'ready',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  ));
  engine.dispose();
}
