// ignore_for_file: deprecated_member_use

import 'dart:ui';
import 'package:flutter/material.dart';

// ─────────────── LIGHT THEME COLORS (Evening/White Theme) ────────────────
class AppColors {
  // Sky blue gradient for light theme background (white theme)
  static const gradientColors = [
    Color(0xFF87CEEB),  // Sky blue
    Color(0xFF9DD9F0),  // Light sky blue
    Color(0xFFB0E0E6),  // Powder blue
    Color(0xFFC5E8F7),  // Very light blue
    Color(0xFFE0F2FE),  // Near white blue
  ];
  static const gradientStops = [0.0, 0.23, 0.52, 0.73, 1.0];

  static const primaryRed = Color(0xFFFF161F);
  static const primaryBlue = Color(0xFF4A54E5);
  static const textDark = Color(0xFF1F2937);
  static const textLight = Color(0xFF6B7280);
  static const divider = Color(0xFFD1D5DB);
  static const glassWhite = Colors.white;
  static const shadowColor = Color(0x0A000000);

  static Color glassShadow = Colors.black.withOpacity(0.05);

  // Light theme specific colors
  static const lightBackground = Color(0xFFF0F9FF);
  static const lightCard = Color(0xFFFFFFFF);
  static const lightBorder = Color(0xFFDEE2E6);

  // White theme sheet and container colors
  static const lightSheetBackground = Color(0xFFE7EFFC);  // Light blue for bottom sheets
  static const lightButtonGradientStart = Color(0xFF5B7CFA);
  static const lightButtonGradientEnd = Color(0xFF3A2DB5);
}

// ─────────────── DARK THEME COLORS ────────────────
class AppColorsDark {
  static const gradientColors = [
    Color(0xFF1E1A4D),
    Color(0xFF19153F),
    Color(0xFF151136),
    Color(0xFF120E30),
    Color(0xFF0F0B29),
    Color(0xFF0C0923),
    Color(0xFF0A081E),
  ];
  static const gradientStops = [0.0, 0.18, 0.38, 0.58, 0.76, 0.9, 1.0];
  static const primaryRed = Color(0xFFFF161F);
  static const textDark = Colors.white;
  static const divider = Colors.white24;
  static const glassWhite = Colors.white;
}

// ─────────────── THEME HELPER EXTENSION ────────────────
extension ThemeHelper on BuildContext {
  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;

  Color get sheetBackground {
    return isDarkMode ? RidenColors.sheetBackground : AppColors.lightSheetBackground;
  }

  Color get textPrimary {
    return isDarkMode ? Colors.white : AppColors.textDark;
  }

  Color get textSecondary {
    return isDarkMode ? RidenColors.textSecondary : AppColors.textLight;
  }
}

// ─────────────── RIDEN CUSTOM DARK PALETTE ────────────────
abstract class RidenColors {
  // ── BACKGROUNDS & SURFACES ──────────────────────────────────────────
  static const Color backgroundBase = Color(0xFF0A081E);
  static const Color sheetBackground = Color(0xFF100D30);
  static const Color containerGray = Color(0xFF1E1A4D);
  static const Color glassSurface = Color(0x99262260);
  static const Color glassBorder = Color(0x33FFFFFF);
  
  // ── BRAND COLORS ────────────────────────────────────────────────────
  static const Color brandRed = Color(0xFFEA4242);
  static const Color brandRedGlow = Color(0x80EA4242);
  static const Color primaryBlue = Color(0xFF4A54E5);
  static const Color accentCyan = Color(0xFF12C5ED);
  static const Color successGreen = Color(0xFF26A766);
  static const Color indicatorGreen = Color(0xFF12ED7B);
  static const Color warningGold = Color(0xFFC2B324);
  static const Color warningYellow = Color(0xFFFAE527);

  // ── DRIVER ACCENT (from the Riden Driver icon) ───────────────────────
  /// The icon's orange: fares and earnings only — the one warm touch that
  /// tells the driver app from the passenger app. Dark on indigo, deeper on light.
  static const Color moneyOrange = Color(0xFFFFA457);
  static const Color moneyOrangeLight = Color(0xFFC2410C);
  static Color money(bool dark) => dark ? moneyOrange : moneyOrangeLight;

  // ── ROUTE (same as the passenger app) ───────────────────────────────
  static const Color routeCasing = Color(0xFF0D0A33);
  static const Color routeCoreStart = Color(0xFF8CC4FF);
  static const Color routeCoreEnd = Color(0xFF4F46E5);
  /// Passenger / drop-off markers match the passenger app.
  static const Color passengerTeal = Color(0xFF12B5CF);
  static const Color passengerTealLight = Color(0xFF52D6EA);
  static const Color destinationVioletLight = Color(0xFFA897FF);
  static const Color destinationVioletDeep = Color(0xFF5B3FD8);

  /// The drop-off flag on the map.
  static const Color destinationFlagLight = Color(0xFFFFB86B);
  static const Color destinationFlagDeep = Color(0xFFF26A1B);

  // ── BUTTON STATES & GRADIENTS ───────────────────────────────────────
  static const Color buttonBlueBg = Color(0x1C4A54E5);
  static const Color buttonBlueActive = Color(0xFF4A54E5);
  
  // Active Ride Green Gradient (rgba(38, 167, 102, 0.76) to rgba(15, 65, 40, 0.5776))
  static const Color activeRideGreenStart = Color(0xC226A766);
  static const Color activeRideGreenEnd = Color(0x930F4128);

  // ── SHADOWS ─────────────────────────────────────────────────────────
  static const Color shadowBlue = Color(0xFF4A54E5);
  static const Color shadowCyan = Color(0xFF12C5ED);
  static const Color shadowPurple = Color(0x80CA56FC);
  static const Color shadowYellow = Color(0x70FAE527);
  static const Color shadowRed = Color(0x33FF161F);
  static const Color shadowGold = Color(0x33C2B324);
  static const Color shadowGreen = Color(0x5426A766);

  // ── TEXT ────────────────────────────────────────────────────────────
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFA9B0D6);
  static const Color textHint = Color(0xFF8A8FBF);

  // ── UTILITIES ───────────────────────────────────────────────────────
  static const Color divider = Color(0x22FFFFFF);
  static const Color homeIndicator = Color(0x55FFFFFF);
  static const Color shadowDark = Color(0x40000000);

  // ── GRADIENTS ───────────────────────────────────────────────────────
  static const List<Color> customGradientColors = [
    Color(0x4D12C5ED), // 30% opacity cyan
    Color(0x4DC2B324), // 30% opacity gold
    Color(0x4DFF4004), // 30% opacity orange-red
    Color(0x4DFFFFFF), // 30% opacity white
  ];
  static const List<double> customGradientStops = [0.0, 0.35, 0.70, 1.0];
  static const LinearGradient customGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: customGradientColors,
    stops: customGradientStops,
  );
}


// ─────────────── RIDEN LIGHT BACKGROUND WIDGET (Sky Blue/White Theme) ────────────────
class RidenLightBackground extends StatelessWidget {
  const RidenLightBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Sky blue gradient background
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: AppColors.gradientColors,
                stops: AppColors.gradientStops,
              ),
            ),
          ),
        ),
        // Subtle overlay for depth
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.02),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────── RIDEN DARK BACKGROUND WIDGET ────────────────
class RidenDarkBackground extends StatelessWidget {
  const RidenDarkBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // 1. Gradient background blobs
        Positioned.fill(
          child: CustomPaint(painter: _DarkGradientPainter()),
        ),

        // 2. Frosted glass blur layer
        Positioned.fill(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              decoration: BoxDecoration(
                // semi-transparent white glass tint
                color: Colors.white.withOpacity(0.06),
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withOpacity(0.18),
                    width: 1.2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DarkGradientPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Base: dark navy
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()..color = const Color(0xFF1A1B2E),
    );

    // Warm copper/brown glow — top-left
    _blob(
      canvas,
      center: Offset(w * 0.15, h * 0.30),
      rx: w * 0.70,
      ry: h * 0.50,
      color: const Color(0xFF8B4A35), // warm copper
      alpha: 170,
    );

    // Slightly deeper copper lower-left
    _blob(
      canvas,
      center: Offset(w * 0.05, h * 0.55),
      rx: w * 0.50,
      ry: h * 0.35,
      color: const Color(0xFF6B3828),
      alpha: 130,
    );

    // Teal/slate glow — bottom-right
    _blob(
      canvas,
      center: Offset(w * 0.82, h * 0.68),
      rx: w * 0.70,
      ry: h * 0.52,
      color: const Color(0xFF2E6B72), // teal slate
      alpha: 165,
    );

    // Lighter teal highlight
    _blob(
      canvas,
      center: Offset(w * 0.90, h * 0.50),
      rx: w * 0.40,
      ry: h * 0.30,
      color: const Color(0xFF3D8A8F),
      alpha: 110,
    );

    // Center neutral blend
    _blob(
      canvas,
      center: Offset(w * 0.50, h * 0.50),
      rx: w * 0.55,
      ry: h * 0.40,
      color: const Color(0xFF3A4555),
      alpha: 80,
    );
  }

  void _blob(
    Canvas canvas, {
    required Offset center,
    required double rx,
    required double ry,
    required Color color,
    required int alpha,
  }) {
    final solidColor = Color.fromARGB(
      alpha,
      color.red,
      color.green,
      color.blue,
    );
    final clearColor = Color.fromARGB(0, color.red, color.green, color.blue);

    final paint = Paint()
      ..shader = RadialGradient(colors: solidColor == clearColor ? [solidColor, clearColor] : [solidColor, clearColor]).createShader(
        Rect.fromCenter(center: center, width: rx * 2, height: ry * 2),
      );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(1.0, ry / rx);
    canvas.translate(-center.dx, -center.dy);
    canvas.drawCircle(center, rx, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DarkGradientPainter _) => false;
}
