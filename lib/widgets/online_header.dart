import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';
import 'package:riden_driver_app/widgets/arsb/live_dot.dart';
import 'package:riden_driver_app/widgets/count_up_text.dart';
import 'package:riden_driver_app/widgets/earnings_forecast_row.dart';
import 'glass_container.dart';

class OnlineHeader extends StatelessWidget {
  // The main headline amount at the top — Total Earning.
  final String income;
  final VoidCallback? onNotificationPressed;
  final VoidCallback? onTap;
  final bool isExpanded;
  final String todayEarnings;
  final String ridesComplete;
  final String lastRideEarnings;
  final String? lastRideTime;
  final String weeklyEarnings;
  final VoidCallback? onSeeMoreDetails;
  // Shared privacy toggle (EarningController.earningsHidden) — masks every
  // earning amount on this card (income/today) until the driver taps the
  // eye control. Rides counts are never masked.
  final bool earningsHidden;
  final VoidCallback? onToggleVisibility;

  /// Today's earnings as a number and how to write it. With the TODAY ticker
  /// on (FeatureFlags.todayTicker) the collapsed pill counts up to this when a
  /// trip pays; without them the pill shows [income] as it always did.
  final double? incomeValue;
  final String Function(double)? incomeFormat;

  const OnlineHeader({
    super.key,
    required this.income,
    this.onNotificationPressed,
    this.onTap,
    this.isExpanded = false,
    this.todayEarnings = "\$530.50",
    this.ridesComplete = "15",
    this.lastRideEarnings = "—",
    this.lastRideTime,
    this.weeklyEarnings = "—",
    this.onSeeMoreDetails,
    this.earningsHidden = true,
    this.onToggleVisibility,
    this.incomeValue,
    this.incomeFormat,
  });

  bool get _ticker =>
      FeatureFlags.todayTicker &&
      !isExpanded &&
      incomeValue != null &&
      incomeFormat != null;

  String _mask(String value) => earningsHidden ? '••••' : value;

  @override
  Widget build(BuildContext context) {
    if (isExpanded) {
      return _buildExpandedEarningsCard(context);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        const notificationWidth = 35.0;
        const notificationGap = 8.0;
        final reservedWidth = (notificationWidth + notificationGap) * 2;
        final maxCardWidth = constraints.maxWidth > reservedWidth
            ? constraints.maxWidth - reservedWidth
            : constraints.maxWidth;

        return Stack(
          alignment: Alignment.center,
          children: [
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxCardWidth),
                child: IntrinsicWidth(child: _buildIncomeCard(context)),
              ),
            ),
            Positioned(right: 0, child: _buildNotificationIcon()),
          ],
        );
      },
    );
  }

  Widget _buildExpandedEarningsCard(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final ink = context.textPrimary;
    final secondary = context.textSecondary;
    final outline = isDarkMode
        ? Colors.white.withValues(alpha: 0.14)
        : AppColors.lightBorder;
    final tripDetail = lastRideTime ?? 'No completed trips yet';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: context.sheetBackground,
            borderRadius: BorderRadius.circular(32.r),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDarkMode ? 0.22 : 0.08),
                blurRadius: 24.r,
                offset: Offset(0, 8.h),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 24.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 48.h,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Text(
                        'Today',
                        style: GoogleFonts.outfit(
                          color: ink,
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: GestureDetector(
                          key: const Key('earnings-visibility-toggle'),
                          onTap: onToggleVisibility,
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: EdgeInsets.all(8.r),
                            child: Icon(
                              earningsHidden
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: ink,
                              size: 23.sp,
                            ),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Material(
                          color: isDarkMode
                              ? RidenColors.primaryBlue.withValues(alpha: 0.22)
                              : RidenColors.primaryBlue.withValues(alpha: 0.10),
                          shape: const CircleBorder(),
                          child: InkWell(
                            key: const Key('close-earnings-summary'),
                            customBorder: const CircleBorder(),
                            onTap: onTap,
                            child: Padding(
                              padding: EdgeInsets.all(10.r),
                              child: Icon(Icons.close, color: ink, size: 22.sp),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 4.h),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _mask(todayEarnings),
                    key: const Key('today-earnings-total'),
                    style: GoogleFonts.outfit(
                      color: RidenColors.money(isDarkMode),
                      fontSize: 48.sp,
                      fontWeight: FontWeight.w700,
                      height: 1.05,
                    ),
                  ),
                ),
                SizedBox(height: 22.h),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _buildSummaryTile(
                        isDarkMode: isDarkMode,
                        title: 'Last trip',
                        value: _mask(lastRideEarnings),
                        detail: tripDetail,
                        icon: Icons.near_me,
                        iconColor: RidenColors.primaryBlue,
                        valueColor: RidenColors.money(isDarkMode),
                        secondary: secondary,
                        outline: outline,
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: _buildSummaryTile(
                        isDarkMode: isDarkMode,
                        title: 'Weekly earnings',
                        value: _mask(weeklyEarnings),
                        detail: 'This week',
                        icon: Icons.diamond_outlined,
                        iconColor: RidenColors.primaryBlue,
                        valueColor: RidenColors.money(isDarkMode),
                        secondary: secondary,
                        outline: outline,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 10.h),
                Row(
                  children: [
                    Expanded(
                      child: _buildSummaryTile(
                        isDarkMode: isDarkMode,
                        title: 'Trips today',
                        value: ridesComplete,
                        detail: 'Completed today',
                        icon: Icons.check_circle,
                        iconColor: RidenColors.successGreen,
                        valueColor: ink,
                        secondary: secondary,
                        outline: outline,
                      ),
                    ),
                    const Expanded(child: SizedBox.shrink()),
                  ],
                ),
                if (ArsbUiFlags.earningsForecastRow) ...[
                  SizedBox(height: 12.h),
                  const EarningsForecastRow(),
                ],
                SizedBox(height: 12.h),
                OutlinedButton(
                  onPressed: onSeeMoreDetails,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: RidenColors.primaryBlue,
                    side: BorderSide(color: outline, width: 1.5),
                    shape: const StadiumBorder(),
                    padding: EdgeInsets.symmetric(
                      horizontal: 18.w,
                      vertical: 8.h,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View detail',
                        style: GoogleFonts.outfit(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      SizedBox(width: 8.w),
                      Icon(Icons.chevron_right, size: 18.sp),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryTile({
    required bool isDarkMode,
    required String title,
    required String value,
    required String detail,
    required IconData icon,
    required Color iconColor,
    required Color valueColor,
    required Color secondary,
    required Color outline,
  }) {
    return Container(
      constraints: BoxConstraints(minHeight: 94.h),
      padding: EdgeInsets.fromLTRB(12.w, 12.h, 10.w, 10.h),
      decoration: BoxDecoration(
        color: isDarkMode
            ? Colors.white.withValues(alpha: 0.03)
            : Colors.white.withValues(alpha: 0.6),
        border: Border.all(color: outline, width: 1.5),
        borderRadius: BorderRadius.circular(22.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    color: secondary,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Icon(icon, color: iconColor, size: 18.sp),
            ],
          ),
          SizedBox(height: 3.h),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.outfit(
              color: valueColor,
              fontSize: 22.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.outfit(color: secondary, fontSize: 11.sp),
          ),
        ],
      ),
    );
  }

  Widget _buildIncomeCard(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
        child: GlassContainer(
          radius: 12,
          backgroundColor: isExpanded
              ? context.sheetBackground
              : context.sheetBackground.withValues(alpha: 0.78),
          borderColor: isExpanded
              ? (isDarkMode
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.05))
              : Colors.transparent,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 6.h, horizontal: 12.w),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _ticker
                      ? _buildTicker(context)
                      : Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _mask(income),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.outfit(
                            color: RidenColors.money(isDarkMode),
                            fontSize: isExpanded ? 22.sp : 26.sp,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      SizedBox(width: 6.w),
                      GestureDetector(
                        onTap: onToggleVisibility,
                        behavior: HitTestBehavior.opaque,
                        child: Icon(
                          earningsHidden
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          color: RidenColors.money(isDarkMode),
                          size: isExpanded ? 18.sp : 20.sp,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isExpanded) ...[
                  SizedBox(height: 10.h),
                  Row(
                    children: [
                      Expanded(
                        child: _buildBriefStatCard(
                          context,
                          Icons.work_outline,
                          _mask(todayEarnings),
                          "Today's Earning",
                          money: true,
                        ),
                      ),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: _buildBriefStatCard(
                          context,
                          Icons.directions_car_rounded,
                          ridesComplete,
                          "Rides Complete",
                        ),
                      ),
                    ],
                  ),
                  // ARSB D-5: "Forecast this week" under the stat cards (flag
                  // off = not in the tree, no request).
                  if (ArsbUiFlags.earningsForecastRow)
                    const EarningsForecastRow(),
                  SizedBox(height: 20.h),
                  GestureDetector(
                    onTap: onSeeMoreDetails,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          "See More Details",
                          style: AppTypography.bodyMedium(
                            RidenColors.primaryBlue,
                          ),
                        ),
                        SizedBox(width: 4.w),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: RidenColors.primaryBlue,
                          size: 18.sp,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The "TODAY" ticker (design preview, screen 07): a live dot, the label and
  /// the day's total in DM Mono, which counts up when a trip pays. The privacy
  /// toggle still masks it, and the eye stays.
  Widget _buildTicker(BuildContext context) {
    final ink = context.textPrimary;
    final money = RidenColors.money(
      Theme.of(context).brightness == Brightness.dark,
    );
    return Row(
      key: const Key('today-ticker'),
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const LiveDot(),
        SizedBox(width: 8.w),
        Text(
          'TODAY',
          style: AppTypography.caption(
            ink,
          ).copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.9),
        ),
        SizedBox(width: 8.w),
        if (earningsHidden)
          Text('••••', style: ArsbSignature.mono(money, size: 20))
        else
          CountUpText(
            key: const Key('today-ticker-value'),
            from: incomeValue!,
            value: incomeValue!,
            format: incomeFormat!,
            style: ArsbSignature.mono(money, size: 20),
          ),
        SizedBox(width: 8.w),
        GestureDetector(
          onTap: onToggleVisibility,
          behavior: HitTestBehavior.opaque,
          child: Icon(
            earningsHidden
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            color: ink,
            size: 18.sp,
          ),
        ),
      ],
    );
  }

  static Widget _buildBriefStatCard(
    BuildContext context,
    IconData icon,
    String value,
    String label, {
    bool money = false,
  }) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: isDarkMode
            ? Colors.white.withValues(alpha: 0.03)
            : Colors.black.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(
          color: isDarkMode
              ? Colors.white.withValues(alpha: 0.1)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(4.r),
            decoration: BoxDecoration(
              color: RidenColors.primaryBlue.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6.r),
            ),
            child: Icon(icon, color: RidenColors.primaryBlue, size: 16.sp),
          ),
          SizedBox(width: 8.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: AppTypography.priceMedium(
                    money
                        ? RidenColors.money(isDarkMode)
                        : RidenColors.primaryBlue,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  label,
                  style: AppTypography.caption(
                    isDarkMode ? Colors.white : AppColors.textDark,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationIcon() {
    return GestureDetector(
      onTap: onNotificationPressed,
      child: Container(
        width: 35,
        height: 35,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              Icons.notifications_none_rounded,
              color: Colors.black,
              size: 24.sp,
            ),
            // Unread marker. Previously hardcoded, so it claimed unread
            // activity even when the log was empty.
            if (Get.isRegistered<NotificationController>())
              Positioned(
                top: 8,
                right: 10,
                child: Obx(() {
                  final unread =
                      Get.find<NotificationController>().unreadCount.value;
                  if (unread == 0) return const SizedBox.shrink();
                  return Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                  );
                }),
              ),
          ],
        ),
      ),
    );
  }
}
