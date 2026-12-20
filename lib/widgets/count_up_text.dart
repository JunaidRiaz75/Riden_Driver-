import 'package:flutter/material.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';

/// A number that counts to its value: from [from] up to [value] over
/// [duration] (600 ms) with an ease-out curve, written by [format]. When
/// [value] changes later it counts on from wherever it is. With reduced motion
/// on, it simply shows the value.
class CountUpText extends StatelessWidget {
  const CountUpText({
    super.key,
    required this.value,
    required this.format,
    required this.style,
    this.from = 0,
    this.duration = const Duration(milliseconds: 600),
    this.textAlign,
  });

  final double value;
  final double from;
  final Duration duration;
  final String Function(double v) format;
  final TextStyle style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final reduced = ArsbMotion.reduced(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: reduced ? value : from, end: value),
      duration: reduced ? Duration.zero : duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, _) =>
          Text(format(v), style: style, textAlign: textAlign, maxLines: 1),
    );
  }
}
