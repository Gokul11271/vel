import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:pathlume/models/ar_pose.dart';
import 'package:pathlume/models/destination.dart';
import 'package:pathlume/models/floor.dart';
import 'package:pathlume/models/floor_origin.dart';
import 'package:pathlume/models/qr_payload.dart';
import 'package:pathlume/services/repositories/firebase_building_repository.dart';
import 'package:pathlume/features/navigation/presentation/direction_pointer.dart';
import 'package:pathlume/simulator/demo_building.dart';
import 'package:pathlume/simulator/floor_arrows.dart';
import 'package:pathlume/simulator/simulator.dart';
import 'package:pathlume/simulator/virtual_world.dart';
import 'harness.dart';

void main() {
  setUpSimulator();

  testWidgets('map, print, navigate, then map the same floor again with a new QR code', (tester) async {
    await open(tester);
    await createFloor(tester);
    await mapTo(tester, toRoom101, 'Room 101');
    await tap(tester, find.text('Save and create QR code'));
    expect(find.text('Start poster'), findsOneWidget);
    final firstCode = sim.world.posterPayload;
    expect(firstCode, isNotNull);
    // Short texts give large squares that a camera reads easily.
    expect(QrCode.fromData(data: firstCode!, errorCorrectLevel: QrErrorCorrectLevel.M).moduleCount, lessThanOrEqualTo(33));

    await goHome(tester);
    expect(find.textContaining('1 floor'), findsOneWidget);
    expect(await navigateTo(tester, 'Room 101'), 'Reached the end of the arrows.');
    expect(sim.world.distanceToRoom('Room 101'), lessThan(0.6));
    expect(find.text('You have arrived'), findsOneWidget);
    await tap(tester, find.text('Done'));
    await goHome(tester);

    // Second round, on the same floor but to another room.
    await tap(tester, find.text('Test building'));
    await tap(tester, find.text('Map again'));
    await mapTo(tester, toRoom102, 'Room 102');
    await tap(tester, find.text('Save and create QR code'));
    expect(sim.world.posterPayload, isNot(firstCode));

    await goHome(tester);
    expect(await navigateTo(tester, 'Room 102'), 'Reached the end of the arrows.');
    expect(sim.world.distanceToRoom('Room 102'), lessThan(0.6));
    await tap(tester, find.text('Done'));
    expect(sim.world.problems, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    expect(sim.world.isCameraInUse, isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('an unfinished second walk keeps the working map and its QR code', (tester) async {
    await open(tester);
    await createFloor(tester);
    await mapTo(tester, toRoom102, 'Room 102');
    await tap(tester, find.text('Save and create QR code'));
    final code = sim.world.posterPayload;
    await goHome(tester);

    await tap(tester, find.text('Test building'));
    await tap(tester, find.text('Map again'));
    sim.world.standAtPoster();
    await wait(tester);
    await tap(tester, find.text('Add start point'));
    await tap(tester, find.text('Save and create QR code'));
    expect(find.textContaining('Add at least one destination'), findsOneWidget);
    expect(sim.world.newestPayload, code);

    // The walk can go on after the message.
    await walkTo(tester, 0, 3);
    await tap(tester, addNode);
    expect(find.text('Add point 2'), findsOneWidget);

    await goHome(tester);
    expect(await navigateTo(tester, 'Room 102'), 'Reached the end of the arrows.');
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('an outdated poster is refused and the newest one works', (tester) async {
    await open(tester);
    await createFloor(tester);
    await mapTo(tester, toRoom102, 'Room 102');
    await tap(tester, find.text('Save and create QR code'));
    await goHome(tester);
    sim.world.hangNewCodes = false;
    await tap(tester, find.text('Test building'));
    await tap(tester, find.text('Map again'));
    await mapTo(tester, toRoom102, 'Room 102');
    await tap(tester, find.text('Save and create QR code'));
    expect(sim.world.newestPayload, isNot(sim.world.posterPayload));
    await goHome(tester);

    sim.world.standAtPoster();
    await tap(tester, find.text('Scan QR code'));
    await wait(tester);
    expect(find.textContaining('out of date'), findsOneWidget);
    sim.world.hangNewestCode();
    await wait(tester);
    expect(find.text('Room 102'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('navigation continues after the camera was covered', (tester) async {
    await open(tester);
    await createFloor(tester);
    await mapTo(tester, toRoom102, 'Room 102');
    await tap(tester, find.text('Save and create QR code'));
    await goHome(tester);
    sim.world.standAtPoster();
    await tap(tester, find.text('Scan QR code'));
    await wait(tester);
    await tap(tester, find.text('Room 102'));
    await tap(tester, find.text('Start navigation'));
    await tap(tester, find.text('I am facing the poster'));
    final before = sim.session!.route;
    expect(before.length, greaterThan(1));

    sim.conditions.blocked = true;
    await wait(tester, 2);
    sim.conditions.blocked = false;
    await wait(tester, 2);
    final follower = ArrowFollower(sim);
    String? result;
    for (int i = 0; i < 600 && result == null; i++) {
      result = follower.step(0.1);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(result, 'Reached the end of the arrows.');
    expect(sim.world.distanceToRoom('Room 102'), lessThan(0.6));
    await wait(tester);
    expect(find.text('You have arrived'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('drift moves the arrows away from the building', () async {
    sim.conditions.driftDegreesPerMeter = 2;
    final service = sim.createARService();
    await service.startARSession();
    sim.world.turn(left: pi);
    for (int i = 0; i < 100; i++) {
      sim.world.walk(forward: 0.1);
    }
    final ar = sim.session!.arCamera;
    // 10 m straight ahead in the building, but ARCore believes it curved away.
    expect(sim.world.camera.x, closeTo(0, 1e-6));
    expect(ar.x.abs(), inInclusiveRange(1, 2.5));
    service.dispose();
  });

  testWidgets('the demo building can be navigated without mapping first', (tester) async {
    await loadDemoBuilding(sim.repository);
    await open(tester);
    for (final room in ['Room 101', 'Room 102']) {
      expect(await navigateTo(tester, room), 'Reached the end of the arrows.');
      expect(sim.world.distanceToRoom(room), lessThan(1));
      expect(find.byType(DirectionPointer), findsNothing, reason: 'nothing to point at after arriving');
      await goHome(tester);
    }
  });

  test('arrows match the rules tested in FloorGeometryTest.kt', () {
    final straight = FloorArrow.along(const [Vector3D(), Vector3D(z: -10)]);
    expect(straight, hasLength(13));
    expect(straight.first.yaw.abs(), closeTo(pi, 1e-6));
    expect(straight[0].z - straight[1].z, closeTo(0.7, 1e-6));
    final corner = FloorArrow.along(const [Vector3D(), Vector3D(z: 3.4), Vector3D(x: 5, z: 3.4)]);
    expect(corner.first.yaw, closeTo(0, 1e-6));
    expect(corner.last.yaw, closeTo(pi / 2, 1e-6));
    expect(corner.any((a) => a.yaw > 0.52 && a.yaw < 1.05), isTrue);
    expect(FloorArrow.along(const [Vector3D(x: 1), Vector3D(x: 1)]), isEmpty);
    final long = FloorArrow.along(const [Vector3D(), Vector3D(z: 8), Vector3D(x: 9, z: 8)]);
    expect(FloorArrow.visible(long, 0, 0).last.x, inExclusiveRange(0.3, 2), reason: 'not through the wall');
    expect(FloorArrow.visible(long, 1.5, 8).last.x, greaterThan(7));
    expect(FloorArrow.visible(long, 0, 6).first.z, lessThan(1), reason: 'the path behind the visitor stays');
    expect(FloorArrow.visible(long, 0, 0, showAll: true).last.x, greaterThan(7), reason: 'mapping shows every node');
    expect(FloorArrow.visible(const [], 0, 0), isEmpty);
  });

  group('Which stored map is used', () {
    Floor floor(String origin, DateTime updated) => Floor(
          floorId: 'f',
          buildingId: 'b',
          floorNumber: 0,
          name: 'Ground',
          updatedAt: updated,
          destinations: const [Destination(destinationId: 'd', nodeId: 'n', name: 'x', category: 'x')],
          origin: FloorOrigin(
            originId: origin,
            floorId: 'f',
            position: const Vector3D(),
            rotation: const Quaternion4D(),
            qrCodePayload: '',
            createdAt: updated,
          ),
        );
    final old = floor('first', DateTime.utc(2026, 1, 1));
    final recent = floor('second', DateTime.utc(2026, 1, 2));

    test('a new QR code does not accept the previous map', () {
      const code = QRPayload(buildingId: 'b', floorId: 'f', originId: 'second', timestamp: 0);
      expect(FirebaseBuildingRepository.matchesQr(old, code), isFalse);
      expect(FirebaseBuildingRepository.matchesQr(recent, code), isTrue);
    });

    test('an older cloud copy does not replace a newer recording', () {
      expect(FirebaseBuildingRepository.newest(recent, old), same(recent));
      expect(FirebaseBuildingRepository.newest(old, recent), same(recent));
      expect(FirebaseBuildingRepository.newest(null, old), same(old));
    });
  });

  test('walls stop the walker', () {
    expect(sim.world.walk(forward: 5), isFalse);
    expect(VirtualWorld.rooms, hasLength(2));
  });
}
