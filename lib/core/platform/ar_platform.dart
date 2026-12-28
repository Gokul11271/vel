import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../app/widgets.dart';
import '../../services/android_ar_service.dart';
import '../../services/ar_service.dart';
import 'camera_lease.dart';

/// Everything the screens need from the phone's camera. The PC simulator
/// replaces [instance], so the screens themselves run unchanged there.
class ARPlatform {
  const ARPlatform();

  static ARPlatform instance = const ARPlatform();

  ARService createARService() => AndroidARService();

  Widget buildARView() => const _AndroidARView();

  /// Camera preview that reports QR codes while [active].
  Widget buildQrCamera({required bool active, required ValueChanged<String> onCode}) =>
      _QrCamera(active: active, onCode: onCode);
}

class _AndroidARView extends StatelessWidget {
  const _AndroidARView();

  static const _viewType = 'com.pathlume.app/ar_view';

  @override
  Widget build(BuildContext context) {
    return PlatformViewLink(
      viewType: _viewType,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.opaque,
      ),
      onCreatePlatformView: (params) => PlatformViewsService.initSurfaceAndroidView(
        id: params.id,
        viewType: _viewType,
        layoutDirection: TextDirection.ltr,
        creationParams: const <String, dynamic>{},
        creationParamsCodec: const StandardMessageCodec(),
        onFocus: () => params.onFocusChanged(true),
      )
        ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
        ..create(),
    );
  }
}

class _QrCamera extends StatefulWidget {
  final bool active;
  final ValueChanged<String> onCode;

  const _QrCamera({required this.active, required this.onCode});

  @override
  State<_QrCamera> createState() => _QrCameraState();
}

class _QrCameraState extends State<_QrCamera> {
  final CameraUser _camera = CameraUser();

  /// One controller per opening, disposed only while this scanner still has the
  /// camera: disposing any controller stops the camera of all of them.
  MobileScannerController? _controller;

  @override
  void didUpdateWidget(_QrCamera oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      widget.active ? _open() : CameraLease.instance.release(_camera);
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.active) _open();
  }

  void _open() {
    CameraLease.instance.acquire(_camera, open: _start, close: _close);
  }

  Future<bool> _start() async {
    final controller = MobileScannerController(
      cameraResolution: const Size(1920, 1080),
      detectionSpeed: DetectionSpeed.normal,
      facing: CameraFacing.back,
      autoStart: false,
    );
    setState(() => _controller = controller);
    await controller.start();
    // After a failure the preview shows the error, so the scanner stays open.
    return true;
  }

  Future<void> _close() async {
    final controller = _controller;
    _controller = null;
    if (mounted) setState(() {});
    await controller?.dispose();
  }

  @override
  void dispose() {
    CameraLease.instance.release(_camera);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return const ColoredBox(color: Colors.black);
    return MobileScanner(
      key: ObjectKey(controller),
      controller: controller,
      errorBuilder: (context, error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: error.errorCode == MobileScannerErrorCode.permissionDenied
              ? const MessageCard(
                  tone: Tone.error,
                  icon: Icons.no_photography_outlined,
                  title: 'Camera access is needed',
                  text: 'Allow the camera for PathLume in the phone settings, or enter the code instead.',
                )
              : const MessageCard(
                  tone: Tone.error,
                  icon: Icons.error_outline,
                  title: 'The camera could not be opened',
                  text: 'Go back and try again, or enter the code instead.',
                ),
        ),
      ),
      onDetect: (capture) {
        if (!widget.active) return;
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue;
          if (value != null) {
            widget.onCode(value);
            return;
          }
        }
      },
    );
  }
}
