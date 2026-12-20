import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

class RidenSubmitButton extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final bool isLoading;
  final bool isDisabled;

  const RidenSubmitButton({
    super.key,
    required this.text,
    required this.onTap,
    this.isLoading = false,
    this.isDisabled = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: (isLoading || isDisabled) ? null : onTap,
      child: Container(
        width: 325.w,
        height: 40.h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(36.r),
          gradient: const SweepGradient(
            center: Alignment(-0.5898, 0.7782), // at 20.51% 88.91%
            transform: GradientRotation(1.793), // 102.75deg in radians
            colors: [
              Color(0x80F9F9F9),
              Color(0x809C9C9C),
              Color(0x599C9C9C),
              Color(0x80FFFFFF),
              Color(0x80FFFFFF),
              Color(0x599C9C9C),
              Color(0xFFF9F9F9),
              Color(0x80FFFFFF),
              Color(0x80F9F9F9),
              Color(0x809C9C9C),
            ],
            stops: [
              0.0,
              0.107,
              0.161,
              0.231,
              0.348,
              0.546,
              0.596,
              0.794,
              0.892,
              1.0,
            ],
          ),
        ),
        padding: const EdgeInsets.all(1), // Border width: 1px
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15.r),
            gradient: (isLoading || isDisabled)
                ? LinearGradient(
                    colors: [
                      const Color(0xFF5B7CFA).withValues(alpha: 0.5),
                      const Color(0xFF3A2DB5).withValues(alpha: 0.5)
                    ],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  )
                : const LinearGradient(
                    colors: [Color(0xFF5B7CFA), Color(0xFF3A2DB5)],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
          ),
          alignment: Alignment.center,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.w),
            child: isLoading
                ? SizedBox(
                    height: 24.h,
                    width: 24.w,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: RidenColors.textPrimary,
                    ),
                  )
                : Text(
                    text,
                    style: AppTypography.button(RidenColors.textPrimary),
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
          ),
        ),
      ),
    );
  }
}
