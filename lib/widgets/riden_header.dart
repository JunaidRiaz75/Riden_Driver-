import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

class RidenHeader extends StatelessWidget {
  final VoidCallback? onBack;
  final bool showBranding;

  const RidenHeader({
    super.key,
    this.onBack,
    this.showBranding = true,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 10.h),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Back Button
            if (onBack != null)
              Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  onTap: onBack,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.arrow_back, color: Colors.black, size: 20.sp),
                  ),
                ),
              ),
            // Centered RIDEN text branding
            if (showBranding)
              Text(
                'RIDEN',
                style: GoogleFonts.audiowide(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.white.withValues(alpha: 0.2)
                      : AppColors.primaryBlue.withValues(alpha: 0.3),
                  fontSize: 45.sp,
                  fontWeight: FontWeight.w400,
                  letterSpacing: 3,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
