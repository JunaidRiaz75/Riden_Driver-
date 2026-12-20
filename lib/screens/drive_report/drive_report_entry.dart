import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/screens/drive_report/drive_report_screen.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';

/// "Drive report" on a finished trip's detail sheet — the quiet way back to a
/// report that was not ready when the ride ended. Tapping it opens
/// [DriveReportScreen], which waits for the report if it is still being made.
class DriveReportEntry extends StatelessWidget {
  const DriveReportEntry({super.key, required this.rideId});

  final String rideId;

  /// Whether a trip's detail sheet offers this row: only while the drive-report
  /// feature is switched on (FeatureFlags.driveReport), for a completed trip
  /// that has an id. With the flag off (the default) no completed trip, old or
  /// new, gains a "Drive report" row.
  static bool shouldShow({required bool isCompletedTrip, required String? rideId}) =>
      FeatureFlags.driveReport && isCompletedTrip && (rideId ?? '').isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final ready = DriveReportService.I.cached(rideId) != null;
    return GestureDetector(
      onTap: () => DriveReportScreen.open(rideId),
      child: GlassContainer(
        radius: 16.r,
        backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
        child: Padding(
          padding: EdgeInsets.all(14.r),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(8.r),
                decoration: BoxDecoration(
                  color: RidenColors.successGreen.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.insights_rounded, color: RidenColors.successGreen, size: 20.sp),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Drive report',
                        style: AppTypography.label(context.textPrimary)
                            .copyWith(fontWeight: FontWeight.w600)),
                    SizedBox(height: 2.h),
                    Text(
                      ready
                          ? 'See how this trip went.'
                          : 'Tap to see how this trip went — it may still be on its way.',
                      style: AppTypography.caption(context.textSecondary),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: context.textSecondary, size: 20.sp),
            ],
          ),
        ),
      ),
    );
  }
}
