import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'conic_border_painter.dart';

class RidenPrimaryButton extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final double? width;
  final double height;
  final bool isLoading;

  // height/radius match the passenger app's RidenPrimaryButton exactly
  // (AppSpacing.buttonRadius = 14); width defaults to filling the parent
  // (like every other button in this app) instead of a fixed raw pixel
  // value, which could overflow or leave gaps on screens narrower/wider
  // than the device this was tuned on.
  const RidenPrimaryButton({
    super.key,
    required this.text,
    required this.onTap,
    this.width,
    this.height = 54,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: isLoading ? null : onTap,
      child: Container(
        width: width ?? double.infinity,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppSpacing.buttonRadius),
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: isLoading 
              ? [const Color(0xFF5B7CFA).withValues(alpha: 0.6), const Color(0xFF3A2DB5).withValues(alpha: 0.6)]
              : [const Color(0xFF5B7CFA), const Color(0xFF3A2DB5)],
            stops: const [0.0, 0.9999],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: ConicBorderPainter(),
              ),
            ),
            Center(
              child: isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : Text(
                    text,
                    style: AppTypography.button(Colors.white),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
