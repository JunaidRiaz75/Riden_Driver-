import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

class TopHeader extends StatelessWidget {
  final VoidCallback? onBack;
  final bool showBackButton;

  const TopHeader({
    super.key,
    this.onBack,
    this.showBackButton = true,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 10.h),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Back Button
            if (showBackButton)
              GestureDetector(
                onTap: onBack ?? () => Get.back(),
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
            
            // Centered RIDEN text (using Transform to ensure true center in Row)
            Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.only(right: 40.w), // Offset the back button width
                  child: Text(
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
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
