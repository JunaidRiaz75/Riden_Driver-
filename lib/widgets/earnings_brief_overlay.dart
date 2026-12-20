import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

class EarningsBriefOverlay extends StatelessWidget {
  final VoidCallback onSeeMoreDetails;
  final VoidCallback onClose;

  const EarningsBriefOverlay({
    super.key,
    required this.onSeeMoreDetails,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onClose,
      behavior: HitTestBehavior.opaque,
      child: Container(
        color: Colors.black.withValues(alpha: 0.4),
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: EdgeInsets.only(top: 80.h, left: 20.w, right: 20.w,bottom: 645.h  ),
            child: GestureDetector(
              onTap: () {}, // Prevent closing when tapping the card itself
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30.r),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.green.withValues(alpha: 0.3),
                      blurRadius: 30.r,
                      spreadRadius: -10,
                      offset: const Offset(0, 20),
                    ),
                  ],
                ),
                child: GlassContainer(
                  radius: 24,
                  backgroundColor: isDarkMode ? const Color(0xFF100D30) : AppColors.lightSheetBackground,
                  borderColor: isDarkMode ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.05),
                  child: Padding(
                      padding: EdgeInsets.all(20.r),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(height: 10.h),
                        Row(
                          children: [
                            Expanded(child: _buildBriefStatCard(context, Icons.work_outline, "\$530.50", "Today's Earning")),
                            SizedBox(width: 16.w),
                            Expanded(child: _buildBriefStatCard(context, Icons.directions_car_rounded, "15", "Rides Complete")),
                          ],
                        ),
                        SizedBox(height: 30.h),
                        GestureDetector(
                          onTap: onSeeMoreDetails,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                "See More Details",
                                style: AppTypography.button(RidenColors.primaryBlue),
                              ),
                              SizedBox(width: 8.w),
                              Icon(Icons.chevron_right_rounded, color: RidenColors.primaryBlue, size: 20.sp),
                            ],
                          ),
                        ),
                        SizedBox(height: 10.h),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBriefStatCard(BuildContext context, IconData icon, String value, String label) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    return GlassContainer(
      radius: 12,
      backgroundColor: isDarkMode ? Colors.white.withValues(alpha: 0.03) : Colors.black.withValues(alpha: 0.03),
      borderColor: isDarkMode ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.08),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 14.h),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.all(6.r),
              decoration: BoxDecoration(
                color: RidenColors.primaryBlue.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6.r),
              ),
              child: Icon(icon, color: RidenColors.primaryBlue, size: 20.sp),
            ),
            SizedBox(width: 12.w),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: AppTypography.priceMedium(RidenColors.primaryBlue),
                ),
                Text(
                  label,
                  style: AppTypography.caption(isDarkMode ? Colors.white : AppColors.textDark),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
