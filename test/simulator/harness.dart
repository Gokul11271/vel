import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/app/app.dart';
import 'package:pathlume/app/widgets.dart';
import 'package:pathlume/core/platform/ar_platform.dart';
import 'package:pathlume/features/navigation/presentation/direction_pointer.dart';
import 'package:pathlume/core/platform/camera_lease.dart';
import 'package:pathlume/models/ar_pose.dart';
import 'package:pathlume/simulator/simulator.dart';
import 'package:pathlume/simulator/simulator_page.dart';

/// Steps that drive the real app screens inside the virtual building.
late Simulator sim;

void setUpSimulator() {
  // The default test font is much wider than Roboto and would report overflows
  // that do not exist on a phone.
  setUpAll(() async {
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
      roboto.addFont(File('$fonts/Roboto-$weight.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await roboto.load();
  });

  setUp(() {
    CameraLease.instance = CameraLease();
    sim = Simulator();
    ARPlatform.instance = sim;
  });
  tearDown(() => ARPlatform.instance = const ARPlatform());
}

Future<void> wait(WidgetTester tester, [double seconds = 1]) async {
  for (int i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

String phoneText(WidgetTester tester) {
  final phone = find.descendant(of: find.byType(PathlumeApp), matching: find.byType(Text));
  return tester.widgetList<Text>(phone).map((t) => t.data?.replaceAll('\n', ' ')).join(' | ');
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().length != 1) {
    fail('Expected one $finder. On the phone: ${phoneText(tester)}');
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await wait(tester);
}

Future<void> open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SimulatorPage(simulator: sim));
  await wait(tester);
}

/// Walk to a point in the building, as the person mapping it would.
Future<void> walkTo(WidgetTester tester, double x, double z) async {
  final c = sim.world.camera;
  sim.world.turn(left: atan2(c.x - x, c.z - z) - c.heading);
  final distance = Vector3D(x: c.x, z: c.z).horizontalDistanceTo(Vector3D(x: x, z: z));
  for (int i = 0; i < 20; i++) {
    sim.world.walk(forward: distance / 20);
  }
  await wait(tester, 0.3);
}

final addNode = find.textContaining('Add point');

Future<void> mapTo(WidgetTester tester, List<(double, double)> points, String room) async {
  sim.world.standAtPoster();
  await wait(tester);
  await tap(tester, find.text('Add start point'));
  for (final (x, z) in points) {
    await walkTo(tester, x, z);
    await tap(tester, addNode);
  }
  await tap(tester, find.text('Destination'));
  await tester.enterText(find.byType(TextField), room);
  await tap(tester, find.text('Save destination'));
}

const toRoom101 = [(0.0, 3.0), (0.0, 6.0), (0.0, 9.0), (0.0, 12.0), (3.0, 12.0), (6.0, 12.0), (9.4, 12.0)];
const toRoom102 = [(0.0, 3.0), (0.0, 6.0), (-3.0, 6.0), (-6.4, 6.0)];

Future<void> createFloor(WidgetTester tester) async {
  await tap(tester, find.text('Add building'));
  await tester.enterText(find.byType(TextFormField).first, 'Test building');
  await tap(tester, find.text('Create building'));
  if (find.text('Add floor').evaluate().isNotEmpty) await tap(tester, find.text('Add floor'));
  await tester.enterText(find.byType(TextFormField).first, '0');
  await tester.enterText(find.byType(TextFormField).last, 'Ground');
  await tap(tester, find.text('Start mapping'));
}

Future<void> goHome(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator).last).popUntil((r) => r.isFirst);
  await wait(tester);
}

/// Scan the poster, choose [room], align and follow the arrows.
Future<String> navigateTo(WidgetTester tester, String room) async {
  sim.world.standAtPoster();
  await tap(tester, find.text('Scan QR code'));
  await wait(tester);
  await tap(tester, find.text(room).first);
  if (find.text('Start navigation').evaluate().isNotEmpty) await tap(tester, find.text('Start navigation'));
  await wait(tester);
  await tap(tester, find.text('I am facing the poster'));
  expect(find.widgetWithText(MessageCard, 'Turn around'), findsOneWidget, reason: 'the path starts behind the visitor');
  final pointer = tester.widget<DirectionPointer>(find.byType(DirectionPointer));
  expect(pointer.bearingRadians.abs(), greaterThan(2.2), reason: 'the pointer shows the way before the arrows are in view');

  final follower = ArrowFollower(sim);
  for (int i = 0; i < 600; i++) {
    final result = follower.step(0.1);
    await tester.pump(const Duration(milliseconds: 100));
    if (result != null) {
      await wait(tester);
      return result;
    }
  }
  return 'timeout';
}
