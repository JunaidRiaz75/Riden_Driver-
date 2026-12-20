import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_haptics.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';
import 'package:riden_driver_app/widgets/arsb/press_weight.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';

/// Which accent a button is filled with.
enum ArsbTone { primary, success, warning, error }

/// A filled button in the app's own button language (RidenPrimaryButton:
/// 14 px radius, two-shade gradient, conic edge), in any [ArsbTone].
///
/// At least 48 dp tall; while [loading] it keeps its width and shows a
/// spinner in place of the label, so nothing shifts. A [highStakes] button
/// carries the [PressWeight] feel.
class ArsbButton extends StatelessWidget {
  const ArsbButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.tone = ArsbTone.primary,
    this.icon,
    this.loading = false,
    this.highStakes = false,
    this.height = 52,
    this.expand = true,
  }) : assert(height >= 48);

  final String label;

  /// Null disables the button.
  final VoidCallback? onPressed;
  final ArsbTone tone;
  final IconData? icon;
  final bool loading;
  final bool highStakes;
  final double height;
  final bool expand;

  /// The two shades a tone is filled with (left to right).
  ///
  /// Success and error run toward black so the white label keeps WCAG AA
  /// contrast across the whole button (the app's brand red stands in for the
  /// theme's error colour, which is a pale pink in dark mode). Amber is light,
  /// so its label is dark instead.
  static List<Color> gradientFor(ArsbTone tone, ArsbPalette p) {
    switch (tone) {
      case ArsbTone.primary:
        return const [
          AppColors.lightButtonGradientStart,
          AppColors.lightButtonGradientEnd,
        ];
      case ArsbTone.success:
        return _deepShade(p.success);
      case ArsbTone.warning:
        return [
          Color.lerp(p.warning, Colors.white, 0.1)!,
          Color.lerp(p.warning, Colors.black, 0.28)!,
        ];
      case ArsbTone.error:
        return _deepShade(RidenColors.brandRed);
    }
  }

  /// The label colour that goes with [gradientFor].
  static Color foregroundFor(ArsbTone tone, ArsbPalette p) => tone == ArsbTone.warning
      ? Colors.black.withValues(alpha: 0.85)
      : p.onFilled;

  static List<Color> _deepShade(Color c) => [
    Color.lerp(c, Colors.black, 0.20)!,
    Color.lerp(c, Colors.black, 0.46)!,
  ];

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final enabled = onPressed != null && !loading;
    final foreground = foregroundFor(tone, p);
    final radius = BorderRadius.circular(AppSpacing.buttonRadius);

    Widget content = Center(
      widthFactor: expand ? null : 1,
      child: loading
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: foreground,
              ),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: foreground, size: 20),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ArsbType.button(foreground),
                  ),
                ),
              ],
            ),
    );

    Widget button = Container(
      width: expand ? double.infinity : null,
      // One line of label always fits this height, even at 1.3x text, so the
      // stack inside is exactly the button: the edge draws around all of it and
      // the label is centred.
      height: height,
      constraints: const BoxConstraints(minWidth: 48),
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: gradientFor(tone, p),
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: ConicBorderPainter(
                  radius: AppSpacing.buttonRadius,
                  lightMode: !p.dark,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: content,
          ),
        ],
      ),
    );

    if (highStakes) {
      button = PressWeight(
        enabled: enabled,
        borderRadius: radius,
        child: button,
      );
    }

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: enabled ? onPressed : null,
      child: Opacity(
        opacity: onPressed == null ? 0.45 : 1,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled
              ? () {
                  if (!highStakes) ArsbHaptics.selection();
                  onPressed!();
                }
              : null,
          child: button,
        ),
      ),
    );
  }
}
