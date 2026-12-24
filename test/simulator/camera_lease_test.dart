import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/core/platform/camera_lease.dart';

void main() {
  late CameraLease lease;
  late List<String> log;
  setUp(() {
    lease = CameraLease();
    log = [];
  });

  Future<bool> acquire(CameraUser user, String name, {Future<bool>? opens, Future<void>? closes}) => lease.acquire(
        user,
        open: () async {
          log.add('open $name');
          return await (opens ?? Future.value(true));
        },
        close: () async {
          log.add('close $name');
          await closes;
          log.add('closed $name');
        },
      );

  test('the next user opens only after the previous one has closed', () async {
    final a = CameraUser(), b = CameraUser();
    final closing = Completer<void>();
    await acquire(a, 'a', closes: closing.future);
    final opened = acquire(b, 'b');
    await pumpEventQueue();
    expect(log, ['open a', 'close a']);
    closing.complete();
    expect(await opened, isTrue);
    expect(log, ['open a', 'close a', 'closed a', 'open b']);
  });

  test('a late release by the old screen leaves the new one alone', () async {
    final a = CameraUser(), b = CameraUser();
    await acquire(a, 'a');
    await acquire(b, 'b');
    await lease.release(a);
    expect(log.last, 'open b');
    expect(lease.isWantedBy(b), isTrue);
  });

  test('an older screen that asks late waits for the newer one', () async {
    final older = CameraUser(), newer = CameraUser();
    await acquire(newer, 'newer');
    final opened = acquire(older, 'older');
    await pumpEventQueue();
    expect(log, ['open newer']);
    await lease.release(newer);
    expect(await opened, isTrue);
    expect(log, ['open newer', 'close newer', 'closed newer', 'open older']);
  });

  test('an older screen that closes while waiting never opens', () async {
    final older = CameraUser(), newer = CameraUser();
    await acquire(newer, 'newer');
    final opened = acquire(older, 'older');
    await lease.release(older);
    expect(await opened, isFalse);
    await lease.release(newer);
    await pumpEventQueue();
    expect(log, ['open newer', 'close newer', 'closed newer']);
  });

  test('a screen left before its turn is skipped', () async {
    final a = CameraUser(), b = CameraUser(), c = CameraUser();
    final opening = Completer<bool>();
    final first = acquire(a, 'a', opens: opening.future);
    await pumpEventQueue();
    final skipped = acquire(b, 'b');
    unawaited(lease.release(b));
    final last = acquire(c, 'c');
    opening.complete(true);
    expect([await first, await skipped, await last], [true, false, true]);
    expect(log, ['open a', 'close a', 'closed a', 'open c']);
  });

  test('a failed open frees the camera and does not block the queue', () async {
    final a = CameraUser(), b = CameraUser();
    expect(await acquire(a, 'a', opens: Future.value(false)), isFalse);
    expect(log.last, 'closed a');
    expect(await lease.acquire(b, open: () => throw StateError('no camera'), close: () async {}), isFalse);
    await lease.release(b);
    expect(await acquire(a, 'again'), isTrue);
  });
}
