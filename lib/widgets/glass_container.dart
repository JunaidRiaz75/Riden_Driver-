import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

class GlassContainer extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final double radius;
  final Color backgroundColor;
  final bool enableBlur;
  final Color? borderColor;
  final List<BoxShadow>? shadows;

  const GlassContainer({
    super.key,
    required this.child,
    this.width,
    this.height,
    required this.radius,
    required this.backgroundColor,
    this.enableBlur = true,
    this.borderColor,
    this.shadows,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveBg = isDark
        ? backgroundColor
        : const Color(0xFFF0F0F0).withValues(alpha: 0.5);
    final effectiveBorder = isDark
        ? (borderColor ?? Colors.white.withValues(alpha: 0.2))
        : Colors.white;

    final glass = Container(
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: effectiveBorder),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: isDark ? 0.25 : 0.6),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 0.3],
                ),
              ),
            ),
          ),
          Center(child: child),
        ],
      ),
    );

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadows ?? _getStandardShadows(isDark),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: enableBlur
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: glass,
              )
            : glass,
      ),
    );
  }

  List<BoxShadow> _getStandardShadows(bool isDark) {
    if (isDark) {
      return [
        BoxShadow(
          offset: Offset(-2, 4),
          blurRadius: 10.r,
          color: Color(0x0D919191),
        ),
        BoxShadow(
          offset: Offset(-7, 17),
          blurRadius: 18.r,
          color: Color(0x0A919191),
        ),
        BoxShadow(
          offset: Offset(-15, 37),
          blurRadius: 24.r,
          color: Color(0x08919191),
        ),
      ];
    }
    return []; // No shadow in light mode
  }
}
