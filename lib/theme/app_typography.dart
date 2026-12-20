import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Centralized typography, ported from the passenger app so both apps render
/// UI text at identical sizes. All sizes are raw logical pixels (NOT .sp) —
/// matching the passenger app's approach exactly guarantees pixel-identical
/// text on the same device, since flutter_screenutil's .sp scaling would
/// otherwise diverge between the two apps' text depending on device size.
class AppTypography {
  AppTypography._();

  /// Test seam: Poppins is fetched by google_fonts at runtime, which a widget
  /// test cannot do (and a golden test then fails on the async font error).
  /// With this off, styles name the family but never trigger a download.
  @visibleForTesting
  static bool useGoogleFonts = true;

  static TextStyle _base({
    required double size,
    required FontWeight weight,
    required Color color,
    double? height,
    double? letterSpacing,
  }) {
    if (!useGoogleFonts) {
      return TextStyle(
        fontFamily: 'Poppins',
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
      );
    }
    return GoogleFonts.poppins(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  /// DM Mono with tabular figures, for the ARSB layer's money and timers (the
  /// digits keep their width as they change). Same test seam as the rest.
  static TextStyle mono(
    Color color, {
    double size = 14,
    FontWeight weight = FontWeight.w500,
    double? height,
    double? letterSpacing,
  }) {
    const features = <FontFeature>[FontFeature.tabularFigures()];
    if (!useGoogleFonts) {
      return TextStyle(
        fontFamily: 'DM Mono',
        fontFeatures: features,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
      );
    }
    return GoogleFonts.dmMono(
      fontFeatures: features,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  // Headings
  static TextStyle h1(Color c) => _base(size: 26, weight: FontWeight.w700, color: c);
  static TextStyle h2(Color c) => _base(size: 22, weight: FontWeight.w700, color: c);
  static TextStyle h3(Color c) => _base(size: 18, weight: FontWeight.w600, color: c);

  // Body
  static TextStyle bodyLarge(Color c) => _base(size: 16, weight: FontWeight.w500, color: c);
  static TextStyle bodyMedium(Color c) => _base(size: 14, weight: FontWeight.w400, color: c);
  static TextStyle bodySmall(Color c) => _base(size: 12, weight: FontWeight.w400, color: c);

  // Labels / buttons
  static TextStyle button(Color c) => _base(size: 16, weight: FontWeight.w600, color: c);
  static TextStyle label(Color c) => _base(size: 13, weight: FontWeight.w500, color: c);
  static TextStyle caption(Color c) => _base(size: 11, weight: FontWeight.w400, color: c);

  // Numeric / price emphasis
  static TextStyle priceLarge(Color c) => _base(size: 20, weight: FontWeight.w700, color: c);
  static TextStyle priceMedium(Color c) => _base(size: 15, weight: FontWeight.w700, color: c);
}

/// Spacing scale, ported from the passenger app — use these instead of
/// magic numbers so density stays consistent between both apps.
class AppSpacing {
  AppSpacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  static const double screenPadding = 20;
  static const double cardRadius = 16;
  static const double buttonRadius = 14;
  static const double inputRadius = 14;
  static const double sheetRadius = 28;
}
