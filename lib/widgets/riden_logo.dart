import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

class RidenLogo extends StatelessWidget {
  final double fontSize;
  final Color? color;

  const RidenLogo({
    super.key,
    this.fontSize = 28,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Text(
      'RIDEN',
      style: GoogleFonts.audiowide(
        fontSize: fontSize,
        fontWeight: FontWeight.w500,
        color: color ?? (Theme.of(context).brightness == Brightness.dark
            ? Colors.white.withValues(alpha: 0.2)
            : AppColors.primaryBlue.withValues(alpha: 0.3)),
        letterSpacing: 2.0,
      ),
    );
  }
}
