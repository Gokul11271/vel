import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/models/ar_pose.dart';
import 'package:pathlume/simulator/demo_building.dart';
import 'package:pathlume/simulator/simulator.dart';
import 'harness.dart';

/// Found on a phone: nodes and arrows were right at first and moved away later.
/// ARCore corrects its coordinates when it sees a place again; only what hangs
/// on an anchor stays in place then.
void main() {
  setUpSimulator();

  /// Where the nodes really are, seen from the poster.
  final truth = [(0.0, 0.0), ...toRoom101];

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  /// How far each point of the arrow path is from its place in the building.
  List<double> errors() {
    final session = sim.session!;
    final start = sim.world.cameraAtPoster;
    return [
      for (int i = 0; i < truth.length; i++)
        session.appearsAt(session.route[i]).horizontalDistanceTo(
            i == 0 ? Vector3D(x: start.x, z: start.z) : Vector3D(x: truth[i].$1, z: truth[i].$2)),
    ];
  }

  testWidgets('mapping: nodes, arrows and the saved map keep their place', (tester) async {
    await open(tester);
    await createFloor(tester);
    sim.conditions.driftDegreesPerMeter = 1;
    await mapTo(tester, toRoom101, 'Room 101');
    expect(errors().reduce(max), greaterThan(0.3), reason: 'the drift must be big enough to prove something');

    sim.session!.correctTracking();
    await wait(tester, 0.3);
    final session = sim.session!;
    expect(errors().reduce(max), lessThan(0.05));
    expect(session.anchors, hasLength(truth.length));
    for (int i = 0; i < truth.length; i++) {
      expect(session.route[i].horizontalDistanceTo(session.anchors[i]), lessThan(0.02), reason: 'arrows meet node $i');
    }

    // Turning around must not move anything.
    for (int i = 0; i < 12; i++) {
      sim.world.turn(left: pi / 6);
      await wait(tester, 0.2);
      expect(errors().reduce(max), lessThan(0.05));
    }

    await tap(tester, find.text('Save and create QR code'));
    await goHome(tester);
    sim.conditions.driftDegreesPerMeter = 0;
    expect(await navigateTo(tester, 'Room 101'), 'Reached the end of the arrows.');
    expect(sim.world.distanceToRoom('Room 101'), lessThan(0.6));
    await close(tester);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('navigation: arrows around the visitor stay when AR corrects itself', (tester) async {
    await loadDemoBuilding(sim.repository);
    await open(tester);
    sim.world.standAtPoster();
    await tap(tester, find.text('Scan QR code'));
    await wait(tester);
    await tap(tester, find.text('Room 101').first);
    await tap(tester, find.text('Start navigation'));
    await wait(tester);
    await tap(tester, find.text('I am facing the poster'));
    sim.conditions.driftDegreesPerMeter = 1;
    final follower = ArrowFollower(sim);
    for (int i = 0; i < 600 && sim.world.camera.z < 9; i++) {
      expect(follower.step(0.1), isNull);
      await tester.pump(const Duration(milliseconds: 100));
    }

    final session = sim.session!;
    final me = Vector3D(x: sim.world.camera.x, z: sim.world.camera.z);
    final before = [for (final p in session.route) session.appearsAt(p)];
    final near = [for (int i = 0; i < before.length; i++) if (before[i].horizontalDistanceTo(me) < 4) i];
    expect(near, isNotEmpty);
    final numbers = List.of(session.route);
    session.correctTracking();
    final jump = near.map((i) => session.appearsAt(numbers[i]).horizontalDistanceTo(before[i])).reduce(max);
    expect(jump, greaterThan(0.3), reason: 'this is what arrows without anchors did');
    await wait(tester, 0.3);
    for (final i in near) {
      expect(session.appearsAt(session.route[i]).horizontalDistanceTo(before[i]), lessThan(0.15), reason: 'point $i');
    }
    expect(session.anchors, isEmpty, reason: 'the anchors of the path are invisible');

    sim.conditions.driftDegreesPerMeter = 0;
    String? result;
    for (int i = 0; i < 600 && result == null; i++) {
      result = follower.step(0.1);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(result, 'Reached the end of the arrows.');
    await close(tester);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
