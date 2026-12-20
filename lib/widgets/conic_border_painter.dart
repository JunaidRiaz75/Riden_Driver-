import 'package:flutter/material.dart';
import 'dart:math' as math;

class ConicBorderPainter extends CustomPainter {
  final double radius;
  final bool onlyTop;
  final bool lightMode;

  ConicBorderPainter({this.radius = 16, this.onlyTop = false, this.lightMode = false});

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;
    final RRect rrect = onlyTop
        ? RRect.fromRectAndCorners(
            rect,
            topLeft: Radius.circular(radius),
            topRight: Radius.circular(radius),
          )
        : RRect.fromRectAndRadius(rect, Radius.circular(radius));

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    final center = Offset(size.width * 0.2051, size.height * 0.8891);
    const startAngle = (102.75 - 32.95) * math.pi / 180;
    const endAngle = (102.75 + 370.52) * math.pi / 180;

    final List<Color> colors = const [
      Color(0x80F9F9F9),
      Color(0x809C9C9C),
      Color(0x599C9C9C),
      Color(0x80FFFFFF),
      Color(0x80FFFFFF),
      Color(0x599C9C9C),
      Color(0xFFF9F9F9),
      Color(0x80FFFFFF),
      Color(0x80F9F9F9),
      Color(0x809C9C9C),
    ];

    paint.shader = SweepGradient(
      center: Alignment(
        (center.dx / size.width) * 2 - 1,
        (center.dy / size.height) * 2 - 1,
      ),
      startAngle: startAngle,
      endAngle: endAngle,
      colors: colors,
      stops: const [
        0.0,
        0.1077,
        0.1612,
        0.2310,
        0.3488,
        0.5466,
        0.5961,
        0.7937,
        0.8922,
        1.0,
      ],
    ).createShader(rect);

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(ConicBorderPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.onlyTop != onlyTop ||
      oldDelegate.lightMode != lightMode;
}
