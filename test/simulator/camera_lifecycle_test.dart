import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/core/platform/ar_platform.dart';
import 'package:pathlume/features/ar/presentation/ar_test_screen.dart';
import 'package:pathlume/features/localization/presentation/qr_scanner_screen.dart';
import 'package:pathlume/features/registration/presentation/floor_registration_screen.dart';
import 'fake_phone.dart';
import 'harness.dart';

/// Leaves and opens camera screens at every awkward moment, against a fake
/// phone with one shared AR session like the real Android code.
void main() {
  setUpSimulator();
  setUp(() => ARPlatform.instance = const FakePhonePlatform());

  final navigatorKey = GlobalKey<NavigatorState>();
  NavigatorState navigator() => navigatorKey.currentState!;

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 848);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(navigatorKey: navigatorKey, home: const Scaffold(body: Text('HOME'))));
  }

  void push(Widget screen) {
    navigator().push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  Widget mapping() => FloorRegistrationScreen(
        buildingId: 'b',
        floorId: 'f',
        floorName: 'Ground',
        repository: sim.repository,
      );
  Widget scanner() => QrScannerScreen(repository: sim.repository);

  Future<void> finish(WidgetTester tester, FakePhone phone) async {
    await tester.pumpWidget(const SizedBox());
    await wait(tester, 5);
    expect(phone.hasSession, isFalse, reason: 'the camera is free after everything is closed');
    expect(phone.isScannerRunning, isFalse);
    phone.dispose();
  }

  testWidgets('mapping starts again after every pause from 0 to 600 ms', (tester) async {
    final phone = FakePhone(tester);
    await start(tester);
    final broken = <String>[];
    // Also leave while AR is still starting (open for 0-500 ms), not only when it runs.
    for (final openFor in [0, 30, 100, 500, 1500]) {
      for (int pause = 0; pause <= 600; pause += 50) {
        push(mapping());
        await tester.pump();
        await tester.pump(Duration(milliseconds: openFor));
        navigator().pop();
        if (pause > 0) {
          await tester.pump();
          await tester.pump(Duration(milliseconds: pause));
        }
        push(mapping());
        await wait(tester, 2);
        final works = phone.hasSession && find.text('Active').evaluate().isNotEmpty;
        if (!works) broken.add('open $openFor ms, pause $pause ms');
        navigator().popUntil((r) => r.isFirst);
        await wait(tester, 2);
      }
    }
    expect(broken, isEmpty, reason: '${broken.length} of 65');
    expect(tester.takeException(), isNull);
    await finish(tester, phone);
  });

  testWidgets('the old screen does not erase what the new one placed', (tester) async {
    final phone = FakePhone(tester);
    await start(tester);
    push(const ArTestScreen());
    await wait(tester, 2);
    navigator().pushReplacement(MaterialPageRoute<void>(builder: (_) => mapping()));
    await wait(tester, 3);
    await tap(tester, find.text('Add start point'));
    await wait(tester, 2);
    expect(phone.anchors, 1);
    expect(phone.hasSession, isTrue);
    await finish(tester, phone);
  });

  // Found on a phone: the button for adding points seemed to be missing. It was
  // disabled, and therefore almost transparent over the camera picture.
  testWidgets('the button for adding points is always there and explains itself', (tester) async {
    final phone = FakePhone(tester)..trackingProblem = 'INSUFFICIENT_FEATURES';
    await start(tester);
    push(mapping());
    void expectButton(String label) {
      final button = find.widgetWithText(FilledButton, label);
      expect(button.hitTestable(), findsOneWidget);
      expect(tester.widget<FilledButton>(button).enabled, isTrue);
    }

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expectButton('Add start point');
    await wait(tester, 2);
    expectButton('Add start point');
    await tap(tester, find.text('Add start point'));
    expect(find.descendant(of: find.byType(SnackBar), matching: find.textContaining('plain surface')), findsOneWidget);
    expect(phone.anchors, 0);

    phone.trackingProblem = null;
    await wait(tester, 6);
    await tap(tester, find.text('Add start point'));
    await wait(tester, 1);
    expect(phone.anchors, 1);
    expectButton('Add point 1');
    phone.trackingProblem = 'EXCESSIVE_MOTION';
    await wait(tester, 1);
    expectButton('Add point 1');
    await finish(tester, phone);
  });

  // Most of these seeds caught a bug while the camera hand-over was written.
  for (final seed in [1, 2, 4, 7, 8, 21, 24, 28, 35, 39]) {
    testWidgets('400 random screen changes, run $seed', (tester) async {
      final random = Random(seed);
      final phone = FakePhone(
        tester,
        random: Random(seed + 100),
        cameraCloses: Duration(milliseconds: seed.isEven ? 0 : 400),
      );
      await start(tester);
      final names = <String>['home'];
      final history = <String>[];
      for (int i = 1; i <= 400; i++) {
        if (names.length > 1) {
          navigator().pop();
          names.removeLast();
        } else {
          final name = ['mapping', 'AR test', 'scanner'][random.nextInt(3)];
          push(switch (name) { 'mapping' => mapping(), 'AR test' => const ArTestScreen(), _ => scanner() });
          names.add(name);
        }
        final pause = random.nextInt(3) == 0 ? 0 : random.nextInt(700);
        history.add('${names.last} +$pause');
        if (pause > 0) {
          await tester.pump();
          await tester.pump(Duration(milliseconds: pause));
        }
        if (i % 9 == 0) {
          await wait(tester, 5);
          final reason = 'step $i after ${history.skip(max(0, history.length - 6)).join(', ')}';
          switch (names.last) {
            case 'home':
              expect((phone.hasSession, phone.isScannerRunning), (false, false), reason: reason);
            case 'scanner':
              expect(phone.isScannerRunning, isTrue, reason: reason);
            default:
              expect(phone.hasSession, isTrue, reason: reason);
              expect(find.text('Active'), findsOneWidget, reason: reason);
          }
        }
      }
      expect(phone.conflicts, isEmpty);
      expect(tester.takeException(), isNull);
      await finish(tester, phone);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
