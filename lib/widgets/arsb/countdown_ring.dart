import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';

/// A sweeping ring with the seconds left in its centre: the one countdown
/// look used by the safety-style prompts (risk challenge, grace periods).
///
/// It is a plain widget over controller state: give it the whole seconds that
/// remain and the total; between ticks it eases the arc linearly, so the
/// sweep is continuous. The ring shrinks as time runs out and the number is
/// always visible, so meaning never rests on colour alone.
class CountdownRing extends StatelessWidget {
  const CountdownRing({
    super.key,
    required this.secondsRemaining,
    required this.totalSeconds,
    this.size = 32,
    this.strokeWidth = 3,
    this.color,
    this.semanticsLabel,
  }) : assert(totalSeconds > 0);

  final int secondsRemaining;
  final int totalSeconds;
  final double size;
  final double strokeWidth;

  /// The arc; the palette's primary by default.
  final Color? color;

  /// Replaces the default "N seconds remaining" screen-reader text.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final left = secondsRemaining.clamp(0, totalSeconds);
    final value = left / totalSeconds;
    final reduced = ArsbMotion.reduced(context);
    final ring = color ?? p.primary;
    final label =
        semanticsLabel ??
        AppLocalizations.of(context).arsbCountdownSemantics(left);

    return Semantics(
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: value),
          duration: reduced ? Duration.zero : const Duration(seconds: 1),
          curve: Curves.linear,
          builder: (context, v, _) => CustomPaint(
            painter: _RingPainter(
              value: v,
              color: ring,
              track: p.outline.withValues(alpha: p.dark ? 0.5 : 0.8),
              strokeWidth: strokeWidth,
            ),
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(strokeWidth + 1),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$left',
                    // Decorative: the label above carries the meaning, and a
                    // scaled digit would not fit inside the ring.
                    textScaler: TextScaler.noScaling,
                    style: ArsbType.labelSmall(p.onSurface).copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.value,
    required this.color,
    required this.track,
    required this.strokeWidth,
  });

  final double value;
  final Color color;
  final Color track;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arc = rect.deflate(strokeWidth / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = track;
    canvas.drawArc(arc, 0, math.pi * 2, false, base);
    if (value <= 0) return;
    final sweep = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth
      ..color = color;
    canvas.drawArc(arc, -math.pi / 2, math.pi * 2 * value, false, sweep);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value ||
      old.color != color ||
      old.track != track ||
      old.strokeWidth != strokeWidth;
}
