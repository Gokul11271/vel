import 'dart:math';
import 'package:flutter/material.dart';

/// An arrow lying in front of the visitor that always points along the path,
/// also when the arrows on the floor are behind them.
class DirectionPointer extends StatefulWidget {
  /// 0 is straight ahead, positive is to the right.
  final double bearingRadians;
  const DirectionPointer({super.key, required this.bearingRadians});

  @override
  State<DirectionPointer> createState() => _DirectionPointerState();
}

class _DirectionPointerState extends State<DirectionPointer> {
  late double _angle = widget.bearingRadians;

  @override
  void didUpdateWidget(DirectionPointer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Turn the short way round instead of jumping from +180 to -180 degrees.
    final change = widget.bearingRadians - _angle;
    _angle += atan2(sin(change), cos(change));
  }

  @override
  Widget build(BuildContext context) {
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..setEntry(3, 2, 0.004)
        ..rotateX(-0.8),
      child: AnimatedRotation(
        turns: _angle / (2 * pi),
        duration: const Duration(milliseconds: 200),
        child: CustomPaint(
          size: const Size.square(96),
          painter: _PointerPainter(),
        ),
      ),
    );
  }
}

/// Fixed colours: the camera picture behind it does not follow the theme.
class _PointerPainter extends CustomPainter {
  static const _outline = [(0.5, 0.04), (0.88, 0.48), (0.65, 0.48), (0.65, 0.94), (0.35, 0.94), (0.35, 0.48), (0.12, 0.48)];

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addPolygon([for (final (x, y) in _outline) Offset(x * size.width, y * size.height)], true);
    canvas.drawShadow(path, Colors.black, 6, false);
    canvas.drawPath(path, Paint()..color = const Color(0xFF00A3AD));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 4
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_PointerPainter oldDelegate) => false;
}
