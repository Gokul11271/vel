import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/app/app.dart';
import 'package:pathlume/simulator/simulator.dart';
import 'harness.dart';

const _reachedEnd = 'Reached the end of the arrows.';

Future<void> _save(WidgetTester tester) async {
  await tap(tester, find.text('SAVE ROUTE & GENERATE QR'));
  await goHome(tester);
}

Future<void> _mapFloor(WidgetTester tester, List<(double, double)> path, String room) async {
  await open(tester);
  await createFloor(tester);
  await mapTo(tester, path, room);
  await _save(tester);
}

/// Up to the screen that asks the visitor to face the poster.
Future<void> _scanAndChoose(WidgetTester tester, String room) async {
  sim.world.standAtPoster();
  await tap(tester, find.text('NAVIGATE'));
  await wait(tester);
  await tap(tester, find.text(room).first);
  await tap(tester, find.text('START NAVIGATION'));
  await wait(tester);
}

final _facingPoster = find.text('I AM FACING THE POSTER');

Future<String?> _follow(WidgetTester tester, {double seconds = 60}) async {
  final follower = ArrowFollower(sim);
  for (int i = 0; i < seconds * 10; i++) {
    final result = follower.step(0.1);
    await tester.pump(const Duration(milliseconds: 100));
    if (result != null) {
      await wait(tester);
      return result;
    }
  }
  return null;
}

void _scenario(String name, Future<void> Function(WidgetTester) body, {bool isOpenIssue = false}) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    expect(sim.world.isCameraInUse, isFalse);
  }, skip: isOpenIssue, timeout: const Timeout(Duration(minutes: 3)));
}

void main() {
  setUpSimulator();

  group('works:', () {
    _scenario('two buildings, each with its own poster', (tester) async {
      await _mapFloor(tester, toRoom102, 'Room 102');
      final first = sim.world.posterPayload;
      await tap(tester, find.text('REGISTER BUILDING'));
      await tester.enterText(find.byType(TextFormField).first, 'Second');
      await tap(tester, find.text('CREATE BUILDING'));
      await tap(tester, find.text('START FLOOR REGISTRATION'));
      await mapTo(tester, toRoom101, 'Room 101');
      await _save(tester);
      expect(await navigateTo(tester, 'Room 101'), _reachedEnd);
      await tap(tester, find.text('DONE'));
      await goHome(tester);

      sim.world.posterPayload = first;
      expect(await navigateTo(tester, 'Room 102'), _reachedEnd);
      await tap(tester, find.text('DONE'));
      await goHome(tester);

      await tap(tester, find.text('Second'));
      sim.world.standAtPoster();
      await tap(tester, find.text('START NAVIGATION'));
      await wait(tester);
      expect(find.textContaining('different building'), findsOneWidget);
    });

    _scenario('a second floor in the same building', (tester) async {
      await _mapFloor(tester, toRoom102, 'Room 102');
      final ground = sim.world.posterPayload;
      await tap(tester, find.text('Test building'));
      await tap(tester, find.text('ADD FLOOR'));
      await tester.enterText(find.byType(TextFormField).first, '1');
      await tester.enterText(find.byType(TextFormField).last, 'First');
      await tap(tester, find.text('START FLOOR REGISTRATION'));
      await mapTo(tester, toRoom101, 'Room 101');
      await _save(tester);
      expect(await navigateTo(tester, 'Room 101'), _reachedEnd);
      await tap(tester, find.text('DONE'));
      await goHome(tester);
      sim.world.posterPayload = ground;
      expect(await navigateTo(tester, 'Room 102'), _reachedEnd);
    });

    _scenario('stopping halfway and starting again three times', (tester) async {
      await _mapFloor(tester, toRoom102, 'Room 102');
      for (int i = 0; i < 3; i++) {
        await _scanAndChoose(tester, 'Room 102');
        await tap(tester, _facingPoster);
        await _follow(tester, seconds: 4);
        await tap(tester, find.text('EXIT NAV'));
        await tap(tester, find.text('STOP NAVIGATION'));
        await goHome(tester);
      }
      expect(await navigateTo(tester, 'Room 102'), _reachedEnd);
      expect(sim.world.problems, isEmpty);
    });

    _scenario('camera covered at the start', (tester) async {
      await _mapFloor(tester, toRoom102, 'Room 102');
      sim.conditions.blocked = true;
      await _scanAndChoose(tester, 'Room 102');
      expect(_facingPoster, findsNothing);
      sim.conditions.blocked = false;
      await wait(tester);
      await tap(tester, _facingPoster);
      expect(await _follow(tester), _reachedEnd);
    });

    _scenario('aligning again halfway', (tester) async {
      await _mapFloor(tester, toRoom101, 'Room 101');
      await _scanAndChoose(tester, 'Room 101');
      await tap(tester, _facingPoster);
      await _follow(tester, seconds: 6);
      await tap(tester, find.text('RE-ALIGN'));
      await tap(tester, find.widgetWithText(ElevatedButton, 'RE-ALIGN'));
      sim.world.standAtPoster();
      await wait(tester);
      await tap(tester, _facingPoster);
      expect(await _follow(tester), _reachedEnd);
      expect(sim.world.distanceToRoom('Room 101'), lessThan(0.6));
    });

    _scenario('light tracking drift of 0.2 degrees per metre', (tester) async {
      await _mapFloor(tester, toRoom101, 'Room 101');
      sim.conditions.driftDegreesPerMeter = 0.2;
      expect(await navigateTo(tester, 'Room 101'), _reachedEnd);
      expect(sim.world.distanceToRoom('Room 101'), lessThan(1));
    });

    _scenario('codes that are not from this app', (tester) async {
      await _mapFloor(tester, toRoom102, 'Room 102');
      for (final code in ['https://example.com/menu', 'WIFI:S:guest;T:WPA;P:abc;;', 'hello', 'PATHLUME_V1|x|y']) {
        sim.world.posterPayload = code;
        sim.world.standAtPoster();
        await tap(tester, find.text('NAVIGATE'));
        await wait(tester);
        expect(find.textContaining('Invalid QR code'), findsOneWidget, reason: code);
        await goHome(tester);
      }
    });
  });

  group('fixed bug:', () {
    _scenario('AR starts when a mapping screen is reopened quickly', (tester) async {
      await _mapFloor(tester, toRoom102, 'Room 102');
      await tap(tester, find.text('Test building'));
      await tap(tester, find.text('RE-REGISTER FLOOR'));
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('RE-REGISTER FLOOR'));
      await wait(tester, 3);
      expect(sim.world.problems, isEmpty);
      expect(find.text('TRACKING'), findsOneWidget);
    });

    _scenario('RESET restarts AR after it failed to start', (tester) async {
      await open(tester);
      final other = Object();
      sim.world.acquireCamera(other);
      await createFloor(tester);
      expect(find.textContaining('press RESET to restart'), findsOneWidget);
      sim.world.releaseCamera(other);
      await tap(tester, find.text('RESET'));
      await wait(tester, 2);
      expect(find.text('TRACKING'), findsOneWidget);
    });

    _scenario('a visitor who left the route is told to turn back', (tester) async {
      await _mapFloor(tester, toRoom102, 'Room 102');
      await _scanAndChoose(tester, 'Room 102');
      await tap(tester, _facingPoster);
      await walkTo(tester, 0, 6);
      await walkTo(tester, 0, 12);
      await wait(tester, 2);
      expect(find.text('OFF ROUTE'), findsOneWidget);
      expect(find.text('GO STRAIGHT'), findsNothing);
      expect(find.text('TURN AROUND'), findsOneWidget);
    });

    _scenario('the second room on a floor has a direct route', (tester) async {
      await open(tester);
      await createFloor(tester);
      await mapTo(tester, toRoom102, 'Room 102');
      for (final (x, z) in [(-3.0, 6.0), (0.0, 6.0), (0.0, 9.0), (0.0, 12.0), (5.0, 12.0), (9.4, 12.0)]) {
        await walkTo(tester, x, z);
        await tap(tester, addNode);
      }
      await tap(tester, find.text('MARK DESTINATION'));
      await tester.enterText(find.byType(TextField), 'Room 101');
      await tap(tester, find.text('SAVE DESTINATION'));
      await _save(tester);
      await _scanAndChoose(tester, 'Room 101');
      await tap(tester, _facingPoster);
      final route = sim.session!.route;
      double length = 0;
      for (int i = 1; i < route.length; i++) {
        length += route[i].horizontalDistanceTo(route[i - 1]);
      }
      expect(length, lessThan(22), reason: 'the direct walk is 20.5 m');
    });

    for (final button in ['back', 'RESET']) {
      _scenario('$button asks before it throws away an unsaved map', (tester) async {
        await open(tester);
        await createFloor(tester);
        await mapTo(tester, toRoom102, 'Room 102');
        await tester.tap(button == 'back' ? find.byType(BackButton) : find.text('RESET'));
        await wait(tester);
        expect(find.byType(AlertDialog), findsOneWidget);
        await tap(tester, find.text('KEEP MAPPING'));
        await _save(tester);
        expect(await navigateTo(tester, 'Room 102'), _reachedEnd, reason: 'the map is still complete');
      });

      _scenario('$button can still delete the map and start again', (tester) async {
        await open(tester);
        await createFloor(tester);
        await mapTo(tester, toRoom102, 'Room 102');
        await tester.tap(button == 'back' ? find.byType(BackButton) : find.text('RESET'));
        await wait(tester);
        await tap(tester, find.text('DELETE'));
        if (button == 'back') await createFloor(tester);
        await wait(tester, 2);
        await mapTo(tester, toRoom101, 'Room 101');
        await _save(tester);
        expect(await navigateTo(tester, 'Room 101'), _reachedEnd);
        expect(sim.world.problems, isEmpty);
      });
    }

    _scenario('a destination is where the mapper stands', (tester) async {
      await open(tester);
      await createFloor(tester);
      sim.world.standAtPoster();
      await wait(tester);
      await tap(tester, find.textContaining('ADD START NODE'));
      for (final (x, z) in [(0.0, 3.0), (0.0, 6.0), (-3.0, 6.0)]) {
        await walkTo(tester, x, z);
        await tap(tester, addNode);
      }
      await walkTo(tester, -6.4, 6);
      await tap(tester, find.text('MARK DESTINATION'));
      await tester.enterText(find.byType(TextField), 'Room 102');
      await tap(tester, find.text('SAVE DESTINATION'));
      await _save(tester);
      expect(await navigateTo(tester, 'Room 102'), _reachedEnd);
      expect(sim.world.distanceToRoom('Room 102'), lessThan(1));
    });

    _scenario('two destinations cannot have the same name', (tester) async {
      await open(tester);
      await createFloor(tester);
      await mapTo(tester, [(0.0, 3.0)], 'Toilet');
      await walkTo(tester, 0, 6);
      await tap(tester, addNode);
      await tap(tester, find.text('MARK DESTINATION'));
      for (final name in ['Toilet', ' toilet ']) {
        await tester.enterText(find.byType(TextField), name);
        await tap(tester, find.text('SAVE DESTINATION'));
        expect(find.textContaining('This floor already has'), findsOneWidget, reason: name);
      }
      await tester.enterText(find.byType(TextField), 'Toilet 2');
      await tap(tester, find.text('SAVE DESTINATION'));
      expect(find.byType(AlertDialog), findsNothing);
      await _save(tester);
      sim.world.standAtPoster();
      await tap(tester, find.text('NAVIGATE'));
      await wait(tester);
      expect(find.text('Toilet'), findsOneWidget);
      expect(find.text('Toilet 2'), findsOneWidget);
    });

    _scenario('a long room name fits', (tester) async {
      await _mapFloor(tester, toRoom102, 'Department of Computer Science and Engineering Laboratory 204');
      await _scanAndChoose(tester, 'Department of Computer Science and Engineering Laboratory 204');
      await tap(tester, _facingPoster);
      expect(tester.takeException(), isNull);
    });

    for (final (size, textScale) in [(const Size(360, 640), 1.0), (const Size(320, 568), 1.0), (const Size(360, 740), 1.3)]) {
      _scenario('fits on ${size.width.toInt()}x${size.height.toInt()} with text x$textScale', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await tester.pumpWidget(PathlumeApp(repository: sim.repository));
        await wait(tester);
        await createFloor(tester);
        await mapTo(tester, toRoom102, 'Room 102');
        await _save(tester);
        await tap(tester, find.text('Test building'));
        await goHome(tester);
        expect(await navigateTo(tester, 'Room 102'), _reachedEnd);
      });
    }
  });
  // See docs/KNOWN_ISSUES.md. A pass here would NOT solve issue 5: alignment and
  // drift must be measured with ARCore on real phones.
  group('open issue 5:', () {
    _scenario('aligning 20 degrees off the poster is noticed', (tester) async {
      await _mapFloor(tester, toRoom101, 'Room 101');
      await _scanAndChoose(tester, 'Room 101');
      sim.world.turn(left: 20 * pi / 180);
      await wait(tester);
      await tap(tester, _facingPoster);
      expect(await _follow(tester), _reachedEnd);
    }, isOpenIssue: true);
  });
}
