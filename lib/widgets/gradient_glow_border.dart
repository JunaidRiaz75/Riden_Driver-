import 'package:flutter/material.dart';
import 'dart:math' as math;

class BorderConfig {
  final BorderRadius borderRadius;
  final List<Color> colors;
  final double thickness;
  final double blurRadius;
  final double spreadRadius;
  final double glowOpacity;
  final BorderStyle borderStyle;
  final bool animate;
  final Duration animationDuration;
  final Curve animationCurve;

  const BorderConfig({
    required this.borderRadius,
    required this.colors,
    this.thickness = 2.0,
    this.blurRadius = 8.0,
    this.spreadRadius = 1.0,
    this.glowOpacity = 0.5,
    this.borderStyle = BorderStyle.solid,
    this.animate = false,
    this.animationDuration = const Duration(seconds: 2),
    this.animationCurve = Curves.linear,
  });
}

class GradientGlowBorder extends StatefulWidget {
  final BorderConfig config;
  final Widget child;

  const GradientGlowBorder({
    super.key,
    required this.config,
    required this.child,
  });

  @override
  State<GradientGlowBorder> createState() => _GradientGlowBorderState();
}

class _GradientGlowBorderState extends State<GradientGlowBorder>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.config.animationDuration,
    );
    if (widget.config.animate) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(GradientGlowBorder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.config.animate != oldWidget.config.animate) {
      if (widget.config.animate) {
        _controller.repeat();
      } else {
        _controller.stop();
      }
    }
    if (widget.config.animationDuration != oldWidget.config.animationDuration) {
      _controller.duration = widget.config.animationDuration;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Stack(
          children: [
            // Glow effect
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: widget.config.borderRadius,
                  boxShadow: [
                    BoxShadow(
                      color: widget.config.colors[0].withValues(alpha: widget.config.glowOpacity),
                      blurRadius: widget.config.blurRadius,
                      spreadRadius: widget.config.spreadRadius,
                    ),
                  ],
                ),
              ),
            ),
            // Border
            Positioned.fill(
              child: CustomPaint(
                painter: _GradientBorderPainter(
                  config: widget.config,
                  rotation: _controller.value * 2 * math.pi,
                ),
              ),
            ),
            // Content
            child!,
          ],
        );
      },
      child: widget.child,
    );
  }
}

class _GradientBorderPainter extends CustomPainter {
  final BorderConfig config;
  final double rotation;

  _GradientBorderPainter({
    required this.config,
    required this.rotation,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = config.borderRadius.toRRect(rect);
    
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = config.thickness;

    if (config.colors.length == 1) {
      paint.color = config.colors[0];
    } else {
      paint.shader = SweepGradient(
        colors: config.colors,
        transform: GradientRotation(rotation),
      ).createShader(rect);
    }

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_GradientBorderPainter oldDelegate) {
    return oldDelegate.rotation != rotation || oldDelegate.config != config;
  }
}
