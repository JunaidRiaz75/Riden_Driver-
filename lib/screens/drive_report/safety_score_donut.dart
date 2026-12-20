import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:riden_driver_app/models/drive_report.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

/// The safety score as a ring that fills clockwise from 12 o'clock, with the
/// number in the middle. Drawn with a [CustomPainter]; no chart package.
///
/// Positive by design: every band is a calm cool or green gradient, and even
/// the lowest is "room to grow" in soft violet — never a red alarm. A trip
/// with no score shows an empty ring and a dash.
class SafetyScoreDonut extends StatelessWidget {
  const SafetyScoreDonut({
    super.key,
    required this.score,
    this.size = 190,
    this.animate = true,
  });

  /// 0–100, or null when the trip had too little data to score.
  final int? score;
  final double size;

  /// Fill the ring in on first show.
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;
    final target = donutFraction(score);
    final colors = donutGradient(score);

    Widget ring(double fraction) => SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: SafetyDonutPainter(
              fraction: fraction,
              colors: colors,
              trackColor: primary.withValues(alpha: isDark ? 0.10 : 0.12),
              strokeWidth: size * 0.085,
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    score == null ? '—' : '$score',
                    key: const Key('safety-score-value'),
                    style: AppTypography.h1(primary)
                        .copyWith(fontSize: size * 0.30, height: 1.05, fontWeight: FontWeight.w700),
                  ),
                  Text('SAFETY SCORE',
                      style: AppTypography.caption(secondary).copyWith(letterSpacing: 1.2)),
                ],
              ),
            ),
          ),
        );

    if (!animate) return ring(target);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: target),
      duration: const Duration(milliseconds: 1000),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => ring(value),
    );
  }
}

/// 0..1 of the ring to fill for [score].
double donutFraction(int? score) => score == null ? 0 : (score.clamp(0, 100)) / 100.0;

/// The arc length, in radians, for a ring filled to [fraction].
double donutSweep(double fraction) => 2 * math.pi * fraction.clamp(0.0, 1.0);

/// The ring's two-colour gradient for [score]'s band.
List<Color> donutGradient(int? score) {
  final band = score == null ? null : safetyBandFor(score);
  switch (band) {
    case SafetyBand.excellent:
      return const [Color(0xFF12ED7B), Color(0xFF26A766)];
    case SafetyBand.great:
      return const [Color(0xFF12C5ED), Color(0xFF26A766)];
    case SafetyBand.good:
      return const [Color(0xFF7296E4), Color(0xFF12C5ED)];
    case SafetyBand.building:
      return const [Color(0xFFB39DFF), Color(0xFF6C5CE7)];
    case null:
      return const [Color(0xFF7296E4), Color(0xFF174AB7)];
  }
}

class SafetyDonutPainter extends CustomPainter {
  SafetyDonutPainter({
    required this.fraction,
    required this.colors,
    required this.trackColor,
    required this.strokeWidth,
  });

  /// 0..1 of the ring filled.
  final double fraction;
  final List<Color> colors;
  final Color trackColor;
  final double strokeWidth;

  static const double _start = -math.pi / 2; // 12 o'clock

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(strokeWidth / 2);

    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = trackColor,
    );

    final sweep = donutSweep(fraction);
    if (sweep <= 0.001) return;
    canvas.drawArc(
      rect,
      _start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        // SweepGradient angles run from 3 o'clock; rotating it a quarter turn
        // back starts the colours at 12 o'clock, where the arc starts, and
        // spreads them over exactly the arc drawn (no seam).
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: math.max(sweep, 0.01),
          colors: colors,
          transform: const GradientRotation(_start),
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(SafetyDonutPainter old) =>
      old.fraction != fraction ||
      old.trackColor != trackColor ||
      old.strokeWidth != strokeWidth ||
      old.colors != colors;
}
