import 'package:get/get.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'dart:async';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/hos_api.dart';

/// True while this driver has a ride (accepted, arrived or driving): the
/// driving clock only ticks then. False when the app can't tell.
bool hosRideActive() {
  try {
    if (Get.isRegistered<BookingController>()) {
      return Get.find<BookingController>().currentBooking?.isActiveRide ==
          true;
    }
  } catch (_) {}
  return false;
}

/// "14-hour" / "13.5-hour" for the limit notes.
String _hourWord(int seconds) => seconds % 3600 == 0
    ? '${seconds ~/ 3600}-hour'
    : '${(seconds / 3600).toStringAsFixed(1)}-hour';

/// "14" / "7.5": a limit in hours.
String _num(int seconds) => seconds % 3600 == 0
    ? '${seconds ~/ 3600}'
    : (seconds / 3600).toStringAsFixed(1);

/// "14 hours" / "70 hours".
String _hours(int seconds) => '${_num(seconds)} hours';

/// The red note under the bars: why new requests are blocked, or null.
/// [limitReason] picks the text; an older server (no reason) gets the 14 h
/// on-duty text exactly as before.
@visibleForTesting
String? hosLimitNote(HosStatus h, {DateTime? now}) {
  if (!h.blockedFromNewRequests) return null;
  final rest = _num(h.requiredRestS);
  switch (h.limitReason ?? HosLimit.onDuty) {
    case HosLimit.driving:
      return "${_hourWord(h.drivingLimitS ?? 13 * 3600)} driving limit "
          "reached — no new requests until $rest consecutive hours off duty.";
    case HosLimit.weekly:
      final at = h.canGoOnlineAt;
      final head =
          "${_hours(h.weeklyLimitS ?? 70 * 3600)} on duty in the last 7 days";
      return at == null
          ? "$head."
          : "$head — you can go online again at ${HosApi.when(at, now: now)}.";
    case HosLimit.onDuty:
      final word = _hourWord(h.limitS);
      return h.onDutyNow
          ? "$word limit reached — you can finish your current trip, but "
              "no new requests until $rest consecutive hours off duty."
          : "$word limit reached — resting "
              "${HosApi.fmt(h.liveRestElapsedS)} of ${HosApi.fmt(h.requiredRestS)}."
              "${h.canGoOnlineAt != null ? " Back online at "
              "${h.canGoOnlineAt!.hour.toString().padLeft(2, '0')}:"
              "${h.canGoOnlineAt!.minute.toString().padLeft(2, '0')}." : ""}";
  }
}

/// The policy paragraph's rule sentence: the server's limits when it sends
/// the driving / 7-day clocks, the original sentence otherwise.
@visibleForTesting
String hosPolicyRule(HosStatus? h) {
  if (h == null || !(h.hasDriving || h.hasWeekly)) {
    return "A driver may not drive for more than a maximum of 14 hours "
        "within a 24-hour period, and adequate rest breaks must be taken to "
        "prevent fatigue and maintain alertness.";
  }
  final parts = <String>[
    if (h.hasDriving) "drive for at most ${_hours(h.drivingLimitS!)}",
    "be on duty for at most ${_hours(h.limitS)}",
  ];
  final rest = _num(h.requiredRestS);
  final week = h.hasWeekly
      ? ", and may be on duty for at most ${_hours(h.weeklyLimitS!)} in any "
          "7 days"
      : "";
  return "A driver may ${parts.join(' and ')} before taking $rest "
      "consecutive hours off duty$week. Adequate rest breaks must be taken "
      "to prevent fatigue and maintain alertness.";
}

class DrivingTimeSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;

  const DrivingTimeSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
  });

  @override
  State<DrivingTimeSheet> createState() => _DrivingTimeSheetState();
}

class _DrivingTimeSheetState extends State<DrivingTimeSheet> {
  HosStatus? _hos;
  Timer? _tick;

  VoidCallback get onHomePressed => widget.onHomePressed;
  VoidCallback get onMenuPressed => widget.onMenuPressed;
  VoidCallback get onBackPressed => widget.onBackPressed;
  VoidCallback get onActionPressed => widget.onActionPressed;
  String get currentActionText => widget.currentActionText;

  @override
  void initState() {
    super.initState();
    _load();
    // 1 s repaint for the live countdown; the API itself is only re-hit
    // every 30 s through HosApi's cache.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _load();
      setState(() {});
    });
  }

  Future<void> _load() async {
    final s = await HosApi.fetch();
    if (mounted && s != null && !identical(s, _hos)) setState(() => _hos = s);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30.h,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: onBackPressed,
            ),
          ),
        ),

        // Bottom Sheet
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(onDismiss: onHomePressed),

                    // Scrollable Content
                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 20.h),
                        child: Column(
                          children: [
                            Center(
                              child: Text(
                                "Driving Time",
                                style: AppTypography.h1(
                                  Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black,
                                ),
                              ),
                            ),
                            SizedBox(height: 30.h),

                            // Live duty clock (GET /drivers/hos) — the
                            // same 14 h cycle the ops console tracks.
                            _buildStatRow(
                                "On-Duty Time",
                                _hos == null
                                    ? "—"
                                    : HosApi.fmt(_hos!.liveOnDutyS)),
                            SizedBox(height: 16.h),
                            // The limit closest to running out (only
                            // the 14 h clock on an older server).
                            _buildStatRow(
                                "Time Remaining",
                                _hos == null
                                    ? "—"
                                    : HosApi.fmt(_bindingRemainingS(_hos!))),
                            SizedBox(height: 16.h),
                            _buildProgress(context),
                            SizedBox(height: 40.h),

                            Text(
                              "Driving Time Policy",
                              style: AppTypography.h3(
                                Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black,
                              ),
                            ),
                            SizedBox(height: 16.h),
                            Text(
                              "To ensure safety, compliance, and operational efficiency, all drivers must adhere to regulated driving hours and rest periods. "
                              "${hosPolicyRule(_hos)} "
                              "Drivers are required to accurately record their driving and rest times, and supervisors will regularly monitor compliance with this policy. Any exceptions must be approved in advance by management. Failure to comply may result in disciplinary action. This policy is designed to protect drivers, passengers, and the public while upholding high standards of safety and responsibility.",
                              style: AppTypography.bodySmall(
                                Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
                              ).copyWith(height: 1.6),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Fixed Bottom Section
                    /* PersistentBottomSection(
                      onHomePressed: onHomePressed,
                      onMenuPressed: onMenuPressed,
                      onActionPressed: onActionPressed,
                      actionText: currentActionText,
                      isHomeActive: true,
                    ), */
                  ],
                ),
              ),
            )),
          ),
        ),
      ],
    );
  }

  int _bindingRemainingS(HosStatus h) {
    final ride = hosRideActive();
    return h.remainingOf(h.bindingLimit(rideActive: ride), rideActive: ride);
  }

  static const _red = Color(0xFFE0263A);
  static const _amber = Color(0xFFE0A008);
  static const _green = Color(0xFF0C8F63);

  Widget _bar(double frac, Color color) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: frac,
          minHeight: 8,
          backgroundColor: Colors.grey.withValues(alpha: 0.25),
          valueColor: AlwaysStoppedAnimation(color),
        ),
      );

  Widget _buildProgress(BuildContext context) {
    final h = _hos;
    if (h == null) return const SizedBox.shrink();
    final note = hosLimitNote(h);
    final List<Widget> bars;
    if (!h.hasDriving && !h.hasWeekly) {
      // An older server: the single 14 h bar, as before.
      final frac = (h.liveOnDutyS / h.limitS).clamp(0.0, 1.0);
      bars = [
        _bar(
          frac,
          h.blockedFromNewRequests
              ? _red
              : frac > 0.8
                  ? _amber
                  : _green,
        ),
      ];
    } else {
      final ride = hosRideActive();
      final blocking = h.blockedFromNewRequests
          ? (h.limitReason ?? HosLimit.onDuty)
          : null;
      Widget row(HosLimit limit, String label) {
        final used = h.usedS(limit, rideActive: ride);
        final of = h.limitOf(limit);
        final frac = (used / of).clamp(0.0, 1.0);
        final color = blocking == limit || frac >= 1.0
            ? _red
            : frac > 0.8
                ? _amber
                : _green;
        return _limitBar(context, label,
            "${HosApi.fmtShort(used)} of ${HosApi.hoursLabel(of)}",
            _bar(frac, color));
      }

      bars = [
        row(HosLimit.onDuty, "On duty today"),
        if (h.hasDriving) ...[
          SizedBox(height: 14.h),
          row(HosLimit.driving, "Driving today"),
        ],
        if (h.hasWeekly) ...[
          SizedBox(height: 14.h),
          row(HosLimit.weekly, "This week"),
        ],
      ];
    }
    return Column(children: [
      ...bars,
      if (note != null)
        Padding(
          padding: EdgeInsets.only(top: 12.h),
          child: Text(note,
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall(_red).copyWith(height: 1.4)),
        ),
    ]);
  }

  Widget _limitBar(
      BuildContext context, String label, String value, Widget bar) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label,
                style: AppTypography.bodyMedium(
                    isDark ? Colors.white : Colors.black)),
            Text(value,
                style: AppTypography.bodySmall(
                    isDark ? Colors.white70 : Colors.black87)),
          ],
        ),
        SizedBox(height: 6.h),
        bar,
      ],
    );
  }

  Widget _buildStatRow(String label, String value) {
    return GlassContainer(
      radius: 16,
      backgroundColor: Colors.white.withValues(alpha: 0.05),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 20.h),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: AppTypography.bodyLarge(
                Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black,
              ),
            ),
            Text(
              value,
              style: AppTypography.priceMedium(RidenColors.primaryBlue),
            ),
          ],
        ),
      ),
    );
  }
}



