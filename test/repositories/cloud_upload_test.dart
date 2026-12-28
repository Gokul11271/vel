import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/models/ar_pose.dart';
import 'package:pathlume/models/ar_tracking_state.dart';
import 'package:pathlume/models/building.dart';
import 'package:pathlume/models/floor.dart';
import 'package:pathlume/navigation_core/registration_engine.dart';
import 'package:pathlume/services/repositories/firebase_building_repository.dart';
import 'package:pathlume/services/repositories/local_building_repository.dart';

/// A cloud whose connection can be switched off.
class _Cloud extends FakeFirebaseFirestore {
  bool online = true;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    if (!online) throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    return super.collection(path);
  }
}

Floor mapFloor(String room) {
  final engine = RegistrationEngine()..initializeRegistration(buildingId: 'b1', floorId: 'f1');
  engine.updateTrackingState(ARTrackingState.initializing);
  engine.updateTrackingState(ARTrackingState.tracking);
  engine.setStartPoint(const ARPose(trackingState: ARTrackingState.tracking));
  engine.startWalking();
  engine.addNode(position: const Vector3D(z: 3));
  engine.markDestination(position: const Vector3D(z: 6), name: room);
  engine.finishAndProcessGraph();
  return Floor(
    floorId: 'f1',
    buildingId: 'b1',
    floorNumber: 0,
    name: 'Ground',
    origin: engine.origin,
    nodes: engine.capturedNodes,
    edges: engine.capturedEdges,
    destinations: engine.capturedDestinations,
    registrationStatus: 'ready',
  );
}

void main() {
  late _Cloud cloud;
  late List<Directory> folders;

  /// A phone; the same [folder] means the app was closed and opened again.
  FirebaseBuildingRepository phone([Directory? folder]) {
    folder ??= Directory.systemTemp.createTempSync('pathlume_phone');
    folders.add(folder);
    return FirebaseBuildingRepository(
      firestore: cloud,
      localFallback: LocalBuildingRepository(overrideDirectory: folder),
    );
  }

  setUp(() {
    cloud = _Cloud();
    folders = [];
  });
  tearDown(() {
    for (final f in folders) {
      if (f.existsSync()) f.deleteSync(recursive: true);
    }
  });

  const building = Building(buildingId: 'b1', name: 'Hospital', address: 'Main road');

  test('a new map can be scanned by another phone', () async {
    final mapper = phone();
    await mapper.saveBuilding(building);
    final floor = mapFloor('Lab');
    await mapper.saveFloor(floor, rethrowCloudErrors: true);
    expect(await mapper.waitingUploads(), 0);

    final visitor = phone();
    final found = await visitor.getFloorByQrPayload(floor.qrPayload);
    expect(found!.destinations.single.name, 'Lab');
    expect(found.nodes, hasLength(floor.nodes.length));
    final seen = (await visitor.getAllBuildings()).single;
    expect((seen.name, seen.address, seen.floors.length), ('Hospital', 'Main road', 1));
  });

  test('a map made offline survives a restart and is uploaded later', () async {
    final mapper = phone();
    cloud.online = false;
    await mapper.saveBuilding(building);
    final floor = mapFloor('Lab');
    await expectLater(mapper.saveFloor(floor, rethrowCloudErrors: true), throwsException);
    expect(await mapper.uploadWaiting(), 2);

    final restarted = phone(folders.first);
    expect(await restarted.waitingUploads(), 2);
    cloud.online = true;
    final listed = (await restarted.getAllBuildings()).single;
    expect((listed.name, listed.floors.length), ('Hospital', 1), reason: 'shown although the cloud does not know it');

    expect(await restarted.uploadWaiting(), 0);
    expect((await phone().getFloorByQrPayload(floor.qrPayload))!.destinations.single.name, 'Lab');
  });

  test('mapping again reaches phones that have the old map', () async {
    final mapper = phone(), visitor = phone();
    await mapper.saveBuilding(building);
    final old = mapFloor('Lab');
    await mapper.saveFloor(old);
    await visitor.getFloorByQrPayload(old.qrPayload);

    final recent = mapFloor('Office');
    await mapper.saveFloor(recent);
    expect((await visitor.getFloorByQrPayload(recent.qrPayload))!.destinations.single.name, 'Office');
  });

  test('the map just made wins even if the clock of the phone is slow', () async {
    final mapper = phone();
    await mapper.saveFloor(mapFloor('Lab'));
    final stored = cloud.collection('buildings').doc('b1').collection('floors').doc('f1');
    for (final date in [Timestamp.fromDate(DateTime.now().add(const Duration(hours: 1))), null]) {
      await stored.update({'updatedAt': date});
      final recent = mapFloor('Office');
      await mapper.saveFloor(recent, rethrowCloudErrors: true);
      expect((await phone().getFloorByQrPayload(recent.qrPayload))!.originId, recent.originId);
      expect((await mapper.getFloorById('b1', 'f1'))!.originId, recent.originId);
    }
  });

  test('looking at the building does not discard a map that waits for its upload', () async {
    final mapper = phone();
    await mapper.saveFloor(mapFloor('Lab'));
    cloud.online = false;
    final recent = mapFloor('Office');
    await mapper.saveFloor(recent);
    cloud.online = true;
    await cloud.collection('buildings').doc('b1').collection('floors').doc('f1').update({'updatedAt': null});
    expect((await mapper.getFloorsForBuilding('b1')).single.originId, recent.originId);
    expect(await mapper.uploadWaiting(), 0);
    expect((await phone().getFloorByQrPayload(recent.qrPayload))!.originId, recent.originId);
  });

  test('an old offline map does not replace a newer one of another phone', () async {
    final first = phone(), second = phone();
    cloud.online = false;
    await first.saveFloor(mapFloor('Old'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    cloud.online = true;
    await second.saveFloor(mapFloor('New'));

    expect(await first.uploadWaiting(), 0);
    expect((await phone().getFloorById('b1', 'f1'))!.destinations.single.name, 'New');
    expect((await first.getFloorById('b1', 'f1'))!.destinations.single.name, 'New');
  });

  test('a floor deleted before its upload does not come back', () async {
    final mapper = phone();
    cloud.online = false;
    await mapper.saveBuilding(building);
    await mapper.saveFloor(mapFloor('Lab'));
    await mapper.deleteFloor('b1', 'f1');
    cloud.online = true;
    expect(await mapper.uploadWaiting(), 0);
    expect(await phone().getFloorsForBuilding('b1'), isEmpty);
    expect((await phone().getAllBuildings()).single.name, 'Hospital');
  });
}
