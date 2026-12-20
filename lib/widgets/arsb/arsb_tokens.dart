import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

/// Motion constants shared by every ARSB surface, so they all move alike.
class ArsbMotion {
  const ArsbMotion._();

  /// Standard entrance: fade + 12 dp upward slide.
  static const Duration entrance = Duration(milliseconds: 250);
  static const Curve entranceCurve = Curves.easeOutCubic;
  static const double entranceSlide = 12;

  /// A banner dropping in from above.
  static const Duration banner = Duration(milliseconds: 300);
  static const double bannerSlide = 48;

  /// A press on a high-stakes button.
  static const Duration press = Duration(milliseconds: 120);

  /// Reduced-motion users get the end state without the movement.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;
}

/// Semantic colour roles for the ARSB layer.
///
/// The driver app's theme has no success / warning "container" roles, and its
/// ColorScheme comes from a red seed that the app's screens do not use for
/// actions. So the roles are DERIVED here, once, from the tokens the app does
/// have; nothing new is introduced:
///
///  * accents: [RidenColors.successGreen], [RidenColors.warningGold],
///    the theme's `colorScheme.error`, [RidenColors.accentCyan] (info) and
///    [RidenColors.primaryBlue] (primary actions, as RidenPrimaryButton uses);
///  * text and surfaces: the app's own `ThemeHelper` (`textPrimary`,
///    `textSecondary`, `sheetBackground`) and the theme's card colour;
///  * containers: the accent washed over the surface; "on container" is the
///    accent pushed toward white (dark) or black (light), which keeps WCAG AA
///    contrast (asserted in test/widgets/arsb_tokens_test.dart).
///
/// Light and dark follow the active theme automatically.
@immutable
class ArsbPalette {
  const ArsbPalette._({
    required this.dark,
    required this.surface,
    required this.sheet,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.outline,
    required this.primary,
    required this.link,
    required this.success,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.error,
    required this.errorContainer,
    required this.onErrorContainer,
    required this.info,
    required this.infoContainer,
    required this.onInfoContainer,
  });

  factory ArsbPalette.of(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final sheet = context.sheetBackground;
    final surface = theme.cardTheme.color ?? theme.colorScheme.surface;
    return ArsbPalette.from(
      dark: dark,
      surface: surface,
      sheet: sheet,
      onSurface: context.textPrimary,
      // The app's light-mode secondary grey is a touch under WCAG AA on its
      // light sheet fill; deepen it a little toward the primary text colour.
      onSurfaceVariant: dark
          ? context.textSecondary
          : Color.lerp(context.textSecondary, context.textPrimary, 0.3)!,
      outline: dark ? RidenColors.glassBorder : AppColors.lightBorder,
      error: theme.colorScheme.error,
    );
  }

  /// The palette for explicit inputs (tests, previews).
  factory ArsbPalette.from({
    required bool dark,
    required Color surface,
    required Color sheet,
    required Color onSurface,
    required Color onSurfaceVariant,
    required Color outline,
    required Color error,
  }) {
    const success = RidenColors.successGreen;
    const warning = RidenColors.warningGold;
    const info = RidenColors.accentCyan;
    return ArsbPalette._(
      dark: dark,
      surface: surface,
      sheet: sheet,
      onSurface: onSurface,
      onSurfaceVariant: onSurfaceVariant,
      outline: outline,
      primary: RidenColors.primaryBlue,
      link: dark
          ? Color.lerp(RidenColors.primaryBlue, Colors.white, 0.5)!
          : RidenColors.primaryBlue,
      success: success,
      successContainer: _container(success, dark, surface),
      onSuccessContainer: _onContainer(success, dark),
      warning: warning,
      warningContainer: _container(warning, dark, surface),
      onWarningContainer: _onContainer(warning, dark),
      error: error,
      errorContainer: _container(error, dark, surface),
      onErrorContainer: _onContainer(error, dark),
      info: info,
      infoContainer: _container(info, dark, surface),
      onInfoContainer: _onContainer(info, dark),
    );
  }

  final bool dark;

  /// A card's fill.
  final Color surface;

  /// A bottom sheet's fill.
  final Color sheet;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color outline;
  final Color primary;

  /// Text-button / link colour: the primary, lightened on dark surfaces where
  /// the raw indigo is too dim to read as text.
  final Color link;
  final Color success;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color warning;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color error;
  final Color errorContainer;
  final Color onErrorContainer;
  final Color info;
  final Color infoContainer;
  final Color onInfoContainer;

  /// White on the filled primary / success / error buttons.
  Color get onFilled => Colors.white;

  static Color _container(Color accent, bool dark, Color surface) =>
      Color.alphaBlend(accent.withValues(alpha: dark ? 0.22 : 0.16), surface);

  static Color _onContainer(Color accent, bool dark) =>
      Color.lerp(accent, dark ? Colors.white : Colors.black, dark ? 0.62 : 0.6)!;

  /// WCAG relative-luminance contrast ratio of [a] on [b].
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }
}

/// The app's type scale under the Material role names the ARSB brief uses.
/// Sizes are the app's own (AppTypography, raw px, Poppins); nothing new.
class ArsbType {
  const ArsbType._();

  static TextStyle titleLarge(Color c) => AppTypography.h2(c);
  static TextStyle titleMedium(Color c) => AppTypography.h3(c);
  static TextStyle bodyMedium(Color c) => AppTypography.bodyMedium(c);
  static TextStyle bodySmall(Color c) => AppTypography.bodySmall(c);
  static TextStyle labelLarge(Color c) =>
      AppTypography.label(c).copyWith(fontWeight: FontWeight.w600);
  static TextStyle labelSmall(Color c) => AppTypography.caption(c);
  static TextStyle button(Color c) => AppTypography.button(c);
}

extension ArsbContext on BuildContext {
  ArsbPalette get arsb => ArsbPalette.of(this);
}

/// The Phase 1 ARSB signature: a 4 px citron bar on the left, a blurred panel
/// and a small mono "ARSB · ..." eyebrow, on ARSB cards only. Signal colours
/// carry meaning only (go = confirmed / money in, thrust = pending or surge,
/// alert = safety). Numbers (money, timers) are set in DM Mono with tabular
/// figures so they do not jitter as they change.
class ArsbSignature {
  const ArsbSignature._();

  static const Color citron = Color(0xFFC6F135);
  static const Color go = Color(0xFF3DDB84);
  static const Color thrust = Color(0xFFF5B942);
  static const Color alert = Color(0xFFF05252);

  /// The blurred panel fill (the preview's rgba(18,15,52,.72)).
  static const Color panel = Color(0xB8120F34);
  static const Color panelBorder = Color(0x1AFFFFFF);

  /// Citron bar width.
  static const double barWidth = 4;

  /// DM Mono, tabular figures, for money and timers.
  static TextStyle mono(
    Color color, {
    double size = 14,
    FontWeight weight = FontWeight.w500,
    double? height,
    double? letterSpacing,
  }) => AppTypography.mono(
    color,
    size: size,
    weight: weight,
    height: height,
    letterSpacing: letterSpacing,
  );
}
