import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/core/platform/ar_platform.dart';

/// The real AR service and QR scanner; only the native camera surface is left out.
class FakePhonePlatform extends ARPlatform {
  const FakePhonePlatform();

  @override
  Widget buildARView() => const ColoredBox(color: Colors.grey);
}

/// Behaves like the Android side of the app (ARCoreManager and mobile_scanner):
/// ONE AR session shared by all screens, calls handled in the order they arrive,
/// and a camera that only one of the two can use.
class FakePhone {
  FakePhone(this.tester, {this.random, this.cameraCloses = Duration.zero}) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_ar, _onArCall);
    messenger.setMockMethodCallHandler(const MethodChannel('com.pathlume.app/ar_events'), (call) async {
      isStreaming = call.method == 'listen';
      return null;
    });
    messenger.setMockMethodCallHandler(_scanner, _onScannerCall);
    messenger.setMockMethodCallHandler(
        const MethodChannel('dev.steenbakker.mobile_scanner/scanner/event'), (_) async => null);
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  static const _ar = MethodChannel('com.pathlume.app/ar_channel');
  static const _scanner = MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');

  final WidgetTester tester;

  /// Makes native calls take a random time.
  final Random? random;

  /// Android gives the camera back only some time after it was closed.
  final Duration cameraCloses;

  late final Timer _timer;
  Future<void> _mainThread = Future.value();

  bool hasSession = false;
  bool isScannerRunning = false;
  bool isStreaming = false;
  bool isCameraBusy = false;
  int sessionAge = 0;

  /// ARCore's reason while it has lost its position.
  String? trackingProblem;
  int sessionsStarted = 0;
  int anchors = 0;
  int routePoints = 0;
  final List<String> conflicts = [];

  Future<T> _run<T>(FutureOr<T> Function() work) {
    final result = _mainThread.then((_) async {
      final r = random;
      if (r != null) await Future<void>.delayed(Duration(milliseconds: r.nextInt(120)));
      return work();
    });
    _mainThread = result.then((_) {}, onError: (_) {});
    return result;
  }

  void _cameraClosed() {
    if (cameraCloses == Duration.zero) return;
    isCameraBusy = true;
    Timer(cameraCloses, () => isCameraBusy = false);
  }

  Future<Object?> _onArCall(MethodCall call) => _run(() {
        switch (call.method) {
          case 'startARSession':
            if (isScannerRunning) {
              conflicts.add('AR started while the QR scanner had the camera');
              return false;
            }
            if (isCameraBusy) throw PlatformException(code: 'CAMERA_BUSY');
            if (!hasSession) sessionAge = 0;
            hasSession = true;
            sessionsStarted++;
          case 'stopARSession':
            if (hasSession) _cameraClosed();
            hasSession = false;
            anchors = 0;
            routePoints = 0;
          case 'addAnchor':
            if (!hasSession) return null;
            anchors++;
            return {
              'id': anchors,
              'position': {'x': 0.0, 'y': 1.4, 'z': 0.0},
              'rotation': {'x': 0.0, 'y': 0.0, 'z': 0.0, 'w': 1.0},
            };
          case 'clearNodeAnchors' || 'resetARSession':
            anchors = 0;
          case 'updateNavigationRoute':
            routePoints = ((call.arguments as Map)['points'] as List).length;
          case 'clearNavigationRoute':
            routePoints = 0;
        }
        return true;
      });

  Future<Object?> _onScannerCall(MethodCall call) => _run(() {
        switch (call.method) {
          case 'state':
            return 1;
          case 'start':
            if (hasSession) {
              conflicts.add('The QR scanner started while AR had the camera');
              throw PlatformException(code: 'busy');
            }
            isScannerRunning = true;
            return {
              'textureId': 1,
              'size': {'width': 1080.0, 'height': 1920.0},
              'numberOfCameras': 1,
            };
          case 'stop':
            if (isScannerRunning) _cameraClosed();
            isScannerRunning = false;
        }
        return null;
      });

  void _tick() {
    if (!isStreaming) return;
    if (hasSession) sessionAge++;
    final state = !hasSession
        ? 'STOPPED'
        : trackingProblem != null
            ? 'PAUSED'
            : sessionAge < 4
                ? 'INITIALIZING'
                : 'TRACKING';
    unawaited(tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'com.pathlume.app/ar_events',
      const StandardMethodCodec().encodeSuccessEnvelope({
        'trackingState': state,
        'isFloorFound': true,
        'trackingProblem': trackingProblem ?? 'NONE',
        'anchors': [
          for (int i = 1; i <= anchors; i++)
            {
              'id': i,
              'position': {'x': 0.0, 'y': 1.4, 'z': 0.0},
              'rotation': {'x': 0.0, 'y': 0.0, 'z': 0.0, 'w': 1.0},
            },
        ],
        'pose': {
          'position': {'x': 0.0, 'y': 1.4, 'z': 0.0},
          'rotation': {'x': 0.0, 'y': 0.0, 'z': 0.0, 'w': 1.0},
          'trackingState': state,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
          'isMarkerPlaced': false,
        },
      }),
      (_) {},
    ));
  }

  void dispose() {
    _timer.cancel();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_ar, null);
    messenger.setMockMethodCallHandler(_scanner, null);
  }
}
