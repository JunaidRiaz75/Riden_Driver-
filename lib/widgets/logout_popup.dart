import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

class LogoutPopup extends StatelessWidget {
  final VoidCallback onLogout;
  final VoidCallback onStay;

  const LogoutPopup({
    super.key,
    required this.onLogout,
    required this.onStay,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: 24.w),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 32.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(32.r),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 20.r,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Logout Icon
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: RidenColors.brandRed.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: RidenColors.brandRed,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.logout_rounded,
                    color: Colors.white,
                    size: 32.sp,
                  ),
                ),
              ),
            ),
            SizedBox(height: 24.h),

            // Title
            Text(
              "Leaving Already?",
              style: AppTypography.h2(Colors.black),
            ),
            SizedBox(height: 12.h),

            // Subtitle
            Text(
              "You'll need to log in again to access your account.",
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium(Colors.black54),
            ),
            SizedBox(height: 32.h),

            // Logout Button
            GestureDetector(
              onTap: onLogout,
              child: Container(
                width: double.infinity,
                height: 56,
                decoration: BoxDecoration(
                  color: RidenColors.brandRed,
                  borderRadius: BorderRadius.circular(16.r),
                  boxShadow: [
                    BoxShadow(
                      color: RidenColors.brandRed.withValues(alpha: 0.3),
                      blurRadius: 12.r,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  "Log Out",
                  style: AppTypography.button(Colors.white),
                ),
              ),
            ),
            SizedBox(height: 16.h),

            // Stay Logged In Button
            GestureDetector(
              onTap: onStay,
              child: Container(
                width: double.infinity,
                height: 56,
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F0FE), // Light blue-ish gray
                  borderRadius: BorderRadius.circular(16.r),
                ),
                alignment: Alignment.center,
                child: Text(
                  "Stay Logged In",
                  style: AppTypography.button(RidenColors.primaryBlue),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
