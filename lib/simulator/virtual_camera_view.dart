import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart' show QrCode, QrErrorCorrectLevel, QrImage;
import '../core/platform/camera_lease.dart';
import '../models/ar_pose.dart';
import '../models/ar_tracking_state.dart';
import 'floor_arrows.dart';
import 'virtual_ar_service.dart';
import 'virtual_world.dart';

/// What the phone camera sees, with the AR overlay when a session is running.
class VirtualCameraView extends StatelessWidget {
  final VirtualWorld world;
  final VirtualARService? Function()? ar;
  final Listenable repaint;

  const VirtualCameraView({super.key, required this.world, required this.repaint, this.ar});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: ClipRect(
          child: CustomPaint(painter: _CameraPainter(world, ar, repaint), size: Size.infinite),
        ),
      );
}

/// The QR scanner's camera: reports the poster when it is close and in view.
class VirtualQrCamera extends StatefulWidget {
  final VirtualWorld world;
  final bool active;
  final ValueChanged<String> onCode;

  const VirtualQrCamera({super.key, required this.world, required this.active, required this.onCode});

  @override
  State<VirtualQrCamera> createState() => _VirtualQrCameraState();
}

class _VirtualQrCameraState extends State<VirtualQrCamera> {
  final CameraUser _camera = CameraUser();
  late final Timer _timer;
  bool _isOpen = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _open();
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) => _scan());
  }

  void _open() {
    final world = widget.world;
    CameraLease.instance.acquire(
      _camera,
      open: () async {
        _isOpen = world.acquireCamera(this);
        if (!_isOpen) world.addProblem('The QR scanner could not open the camera: AR still holds it.');
        return _isOpen;
      },
      close: () async {
        _isOpen = false;
        world.releaseCamera(this);
      },
    );
  }

  void _scan() {
    if (!widget.active || !_isOpen) return;
    final code = widget.world.readablePoster;
    if (code != null) widget.onCode(code);
  }

  @override
  void didUpdateWidget(VirtualQrCamera oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) widget.active ? _open() : CameraLease.instance.release(_camera);
  }

  @override
  void dispose() {
    _timer.cancel();
    CameraLease.instance.release(_camera);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VirtualCameraView(world: widget.world, repaint: widget.world);
}

class _Projection {
  _Projection(this.camera, this.size)
      : _ch = cos(camera.heading),
        _sh = sin(camera.heading),
        _cp = cos(camera.pitch),
        _sp = sin(camera.pitch),
        _focal = size.height / 2 / tan(62 * pi / 360);

  final CameraPose camera;
  final Size size;
  final double _ch, _sh, _cp, _sp, _focal;
  static const _near = 0.1;

  /// Camera space with z as the distance in front of the camera.
  Vector3D toCamera(Vector3D p) {
    final dx = p.x - camera.x, dy = p.y - camera.y, dz = p.z - camera.z;
    final x = dx * _ch - dz * _sh;
    final z = dx * _sh + dz * _ch;
    return Vector3D(x: x, y: dy * _cp + z * _sp, z: -(-dy * _sp + z * _cp));
  }

  Offset _toScreen(Vector3D c) =>
      Offset(size.width / 2 + c.x / c.z * _focal, size.height / 2 - c.y / c.z * _focal);

  Offset? point(Vector3D p) {
    final c = toCamera(p);
    return c.z < _near ? null : _toScreen(c);
  }

  double scaleAt(Vector3D p) => _focal / max(_near, toCamera(p).z);

  Path? polygon(List<Vector3D> points) {
    final cam = [for (final p in points) toCamera(p)];
    final clipped = <Vector3D>[];
    for (int i = 0; i < cam.length; i++) {
      final a = cam[i], b = cam[(i + 1) % cam.length];
      if (a.z >= _near) clipped.add(a);
      if ((a.z >= _near) != (b.z >= _near)) {
        final t = (_near - a.z) / (b.z - a.z);
        clipped.add(Vector3D(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, z: _near));
      }
    }
    if (clipped.length < 3) return null;
    return Path()..addPolygon([for (final c in clipped) _toScreen(c)], true);
  }
}

class _Panel {
  final List<Vector3D> corners;
  final Color color;
  final Vector3D centre;
  final bool isDoor;
  _Panel(this.corners, this.color, {this.isDoor = false})
      : centre = Vector3D(
          x: corners.map((c) => c.x).reduce((a, b) => a + b) / 4,
          y: corners.map((c) => c.y).reduce((a, b) => a + b) / 4,
          z: corners.map((c) => c.z).reduce((a, b) => a + b) / 4,
        );
}

const double _ceiling = 2.6;
const Color _door = Color(0xFF6B3F1F);

List<_Panel> _buildWalls() {
  final result = <_Panel>[];
  void add(double x1, double z1, double x2, double z2, Color color) => result.add(_Panel([
        Vector3D(x: x1, z: z1),
        Vector3D(x: x2, z: z2),
        Vector3D(x: x2, y: _ceiling, z: z2),
        Vector3D(x: x1, y: _ceiling, z: z1),
      ], color, isDoor: color == _door));
  const facingZ = Color(0xFFDDE0E2), facingX = Color(0xFFCDD2D6);
  for (final (cx, cz) in VirtualWorld.cells) {
    final x = cx.toDouble(), z = cz.toDouble();
    bool wall(int dx, int dz) => !VirtualWorld.cells.contains((cx + dx, cz + dz));
    if (wall(0, -1)) add(x, z, x + 1, z, facingZ);
    if (wall(0, 1)) add(x, z + 1, x + 1, z + 1, facingZ);
    if (wall(-1, 0)) add(x, z, x, z + 1, cx == -7 ? _door : facingX);
    if (wall(1, 0)) add(x + 1, z, x + 1, z + 1, cx == 9 ? _door : facingX);
  }
  return result;
}

class _CameraPainter extends CustomPainter {
  _CameraPainter(this.world, this.ar, Listenable repaint) : super(repaint: repaint);

  final VirtualWorld world;
  final VirtualARService? Function()? ar;

  static final _walls = _buildWalls();
  static String? _qrText;
  static QrImage? _qrImage;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFE6E9ED));
    final view = _Projection(world.camera, size);
    final fill = Paint();

    for (final (x, z) in VirtualWorld.cells) {
      void tile(double y, double inset, Color color) {
        final path = view.polygon([
          Vector3D(x: x + inset, y: y, z: z + inset),
          Vector3D(x: x + 1 - inset, y: y, z: z + inset),
          Vector3D(x: x + 1 - inset, y: y, z: z + 1 - inset),
          Vector3D(x: x + inset, y: y, z: z + 1 - inset),
        ]);
        if (path != null) canvas.drawPath(path, fill..color = color);
      }

      tile(0, 0, (x + z).isEven ? const Color(0xFFBDB5A9) : const Color(0xFFC8C1B6));
      tile(_ceiling, 0, (x + z).isEven ? const Color(0xFFDADDE0) : const Color(0xFFE2E5E8));
      if (x % 3 == 0 && z % 3 == 0) tile(_ceiling, 0.2, Colors.white);
    }

    double depth(_Panel p) => view.toCamera(p.centre).z;
    for (final panel in [..._walls]..sort((a, b) => depth(b).compareTo(depth(a)))) {
      final path = view.polygon(panel.corners);
      if (path == null) continue;
      canvas.drawPath(path, fill..color = panel.color);
      final [a, b, _, _] = panel.corners;
      final wood = panel.isDoor
          ? null
          : view.polygon([a, b, Vector3D(x: b.x, y: 0.9, z: b.z), Vector3D(x: a.x, y: 0.9, z: a.z)]);
      if (wood != null) canvas.drawPath(wood, fill..color = const Color(0xFF9A7452));
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x22000000),
      );
    }
    // The start corridor is straight, so nothing hides the poster from within it.
    if (world.camera.x.abs() < 1 && world.camera.z > 0) _paintPoster(canvas, view);
    _paintOverlay(canvas, size);
  }

  void _paintPoster(Canvas canvas, _Projection view) {
    const half = 0.25;
    Vector3D at(double u, double v) =>
        Vector3D(x: VirtualWorld.poster.x + (u - 0.5) * 2 * half, y: VirtualWorld.poster.y - (v - 0.5) * 2 * half, z: 0.01);
    void quad(double u, double v, double w, Color color) {
      final path = view.polygon([at(u, v), at(u + w, v), at(u + w, v + w), at(u, v + w)]);
      if (path != null) {
        canvas.drawPath(path, Paint()..color = color..isAntiAlias = false);
      }
    }

    quad(-0.08, -0.08, 1.16, Colors.white);
    final text = world.posterPayload;
    if (text == null) {
      final centre = view.point(VirtualWorld.poster);
      if (centre != null) _text(canvas, 'START\nPOSTER', centre, view.scaleAt(VirtualWorld.poster) * 0.08, Colors.black54);
      return;
    }
    if (text != _qrText) {
      _qrText = text;
      _qrImage = QrImage(QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.M));
    }
    final qr = _qrImage!;
    final step = 1 / qr.moduleCount;
    for (int row = 0; row < qr.moduleCount; row++) {
      for (int col = 0; col < qr.moduleCount; col++) {
        if (qr.isDark(row, col)) quad(col * step, row * step, step, Colors.black);
      }
    }
  }

  /// Drawn from where ARCore thinks the camera is, exactly as on a phone, so
  /// tracking errors show up as arrows that slide away from the corridor.
  void _paintOverlay(Canvas canvas, Size size) {
    final service = ar?.call();
    if (service == null || service.trackingState != ARTrackingState.tracking) return;
    final view = _Projection(service.arCamera, size);
    const floorY = -VirtualWorld.phoneHeight;

    final arrows = FloorArrow.visible(FloorArrow.along(service.route), view.camera.x, view.camera.z,
        showAll: service.showAll);
    // Farthest first, so that a nearer arrow covers the ones behind it.
    double distance(FloorArrow a) => pow(a.x - view.camera.x, 2) + pow(a.z - view.camera.z, 2) * 1.0;
    for (final arrow in arrows.toList()..sort((a, b) => distance(b).compareTo(distance(a)))) {
      final base = arrow.outline(floorY + 0.03), top = arrow.outline(floorY + 0.07);
      for (int i = 0; i < base.length; i++) {
        final j = (i + 1) % base.length;
        final side = view.polygon([base[i], base[j], top[j], top[i]]);
        if (side != null) canvas.drawPath(side, Paint()..color = Colors.white);
      }
      final face = view.polygon(top);
      if (face != null) canvas.drawPath(face, Paint()..color = const Color(0xFF006973));
    }
    for (final a in service.anchors) {
      _beacon(canvas, view, Vector3D(x: a.x, y: floorY + 0.2, z: a.z), 1, const Color(0xFF00F2FF));
    }
    final dest = service.destination;
    if (dest != null) {
      _beacon(canvas, view, Vector3D(x: dest.x, y: floorY + 0.6, z: dest.z), 2, const Color(0xFFFFD600));
    }
  }

  void _beacon(Canvas canvas, _Projection view, Vector3D p, double scale, Color color) {
    final centre = view.point(p);
    if (centre == null) return;
    final s = view.scaleAt(p) * scale;
    canvas.drawPath(
      Path()
        ..addPolygon([
          centre + Offset(0, -0.15 * s),
          centre + Offset(0.1 * s, 0),
          centre + Offset(0, 0.15 * s),
          centre + Offset(-0.1 * s, 0),
        ], true),
      Paint()..color = color,
    );
  }

  void _text(Canvas canvas, String text, Offset centre, double size, Color color) {
    if (size < 4 || size > 200) return;
    final painter = TextPainter(
      text: TextSpan(text: text, style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.bold)),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, centre - Offset(painter.width / 2, painter.height / 2));
  }

  @override
  bool shouldRepaint(_CameraPainter oldDelegate) => true;
}
