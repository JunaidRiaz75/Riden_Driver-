import 'dart:async';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/swipe_down_dismissible.dart';
import 'package:riden_driver_app/services/hos_api.dart';
import 'package:riden_driver_app/Home_options/driving_time_sheet.dart'
    show hosRideActive;
import 'package:riden_driver_app/Home_options/driver_rewards_section.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/screens/scheduled_rides/scheduled_rides_entry.dart';
import 'package:riden_driver_app/screens/scheduled_rides/scheduled_rides_screen.dart';

class HomeOptionsSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;
  final VoidCallback onGoOffline;
  final VoidCallback onDrivingTimePressed;
  final VoidCallback onWayBillPressed;
  final VoidCallback onEarningsPressed;
  // False while a ride is in progress — Go Offline would otherwise silently
  // abandon it (UI leaves the ride screen, backend never hears the ride
  // ended) — or while the driver is already offline, where there is simply
  // nothing for the button to do.
  final bool canGoOffline;
  // True when canGoOffline is false specifically because the driver is
  // already offline, rather than because of the active-ride guard above —
  // picks which message a disabled tap shows.
  final bool isAlreadyOffline;

  const HomeOptionsSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    required this.onGoOffline,
    required this.onDrivingTimePressed,
    required this.onWayBillPressed,
    required this.onEarningsPressed,
    this.canGoOffline = true,
    this.isAlreadyOffline = false,
  });

  @override
  State<HomeOptionsSheet> createState() => _HomeOptionsSheetState();
}

class _HomeOptionsSheetState extends State<HomeOptionsSheet> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey<SwipeDownDismissibleState> _dismissKey =
      GlobalKey<SwipeDownDismissibleState>();

  void _onHandleDragUpdate(DragUpdateDetails details) {
    _dismissKey.currentState?.handleExternalDragUpdate(details.primaryDelta!);
  }

  void _onHandleDragEnd(DragEndDetails details) {
    _dismissKey.currentState?.handleExternalDragEnd(
      details.primaryVelocity ?? 0,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar (Optional, but keeping consistent)
        Positioned(
          top: 30.h,
          left: 0,
          right: 0,
          child: SafeArea(child: RidenTopBar(onBack: widget.onBackPressed)),
        ),

        // Bottom Sheet
        SwipeDownDismissible(
          key: _dismissKey,
          handleOnly: true,
          onDismiss: widget.onHomePressed,
          child: Align(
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
                  painter: ConicBorderPainter(
                    radius: 30,
                    onlyTop: true,
                    lightMode: Theme.of(context).brightness != Brightness.dark,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Drag Handle — same visual as RidenDragHandle's static
                      // bar; the gesture is wired here instead of through its
                      // own built-in onDismiss so the slide tracks the finger
                      // live via SwipeDownDismissible, instead of only
                      // deciding whether to dismiss after the finger lifts.
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragUpdate: _onHandleDragUpdate,
                        onVerticalDragEnd: _onHandleDragEnd,
                        child: const RidenDragHandle(),
                      ),

                      // Scrollable Content
                      Flexible(
                        child: SingleChildScrollView(
                          controller: _scrollController,
                          padding: EdgeInsets.symmetric(
                            horizontal: 20.w,
                            vertical: 20.h,
                          ),
                          child: Column(
                            children: [
                              Center(
                                child: Text(
                                  "Home Options",
                                  style: AppTypography.h1(
                                    Theme.of(Get.context!).brightness ==
                                            Brightness.dark
                                        ? Colors.white
                                        : Colors.black,
                                  ),
                                ),
                              ),
                              SizedBox(height: 30.h),

                              // Driving Time Card — its live countdown ticks
                              // every second in its own small subtree (see
                              // _DrivingTimeCard) instead of rebuilding this
                              // whole sheet every second the way it used to.
                              _DrivingTimeCard(
                                onTap: widget.onDrivingTimePressed,
                              ),
                              SizedBox(height: 20.h),
                              // Ride Bonus (gold card) — only while the
                              // server returns one; brings its own gap.
                              const RideBonusSlot(),

                              // Way Bill & Earning Grid
                              Row(
                                children: [
                                  Expanded(
                                    child: _buildOptionButton(
                                      icon: Icons.article_outlined,
                                      label: "Way Bill",
                                      onTap: widget.onWayBillPressed,
                                    ),
                                  ),
                                  SizedBox(width: 16.w),
                                  Expanded(
                                    child: _buildOptionButton(
                                      icon:
                                          Icons.account_balance_wallet_outlined,
                                      label: "Earning",
                                      onTap: widget.onEarningsPressed,
                                    ),
                                  ),
                                ],
                              ),
                              // Rides booked ahead (only while the server's
                              // scheduled_reservations_enabled flag is on).
                              ScheduledRidesGate(
                                builder: (_) => Padding(
                                  key: const ValueKey(
                                    'home-options-scheduled-rides',
                                  ),
                                  padding: EdgeInsets.only(top: 16.h),
                                  child: _buildOptionButton(
                                    icon: Icons.event_rounded,
                                    label: "Scheduled rides",
                                    onTap: ScheduledRidesScreen.open,
                                  ),
                                ),
                              ),
                              // "Driver Referral >" — only while the
                              // server's referral program is on for them.
                              const DriverReferralSlot(),
                              SizedBox(height: 24.h),

                              // Go Offline Button
                              GestureDetector(
                                onTap: widget.canGoOffline
                                    ? () {
                                        HapticFeedback.mediumImpact();
                                        widget.onGoOffline();
                                      }
                                    : () {
                                        RidenSnackbar.warning(
                                          title: widget.isAlreadyOffline
                                              ? 'Already offline'
                                              : 'Active ride in progress',
                                          message: widget.isAlreadyOffline
                                              ? 'You are already offline.'
                                              : 'Finish or cancel your current ride before going offline.',
                                        );
                                      },
                                child: Opacity(
                                  opacity: widget.canGoOffline ? 1.0 : 0.4,
                                  child: Container(
                                    width: double.infinity,
                                    height: 45,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(16.r),
                                      gradient: const LinearGradient(
                                        colors: [
                                          Color(0xFFE57373),
                                          Color(0xFFD32F2F),
                                        ],
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.red.withValues(
                                            alpha: 0.3,
                                          ),
                                          blurRadius: 15.r,
                                          spreadRadius: 2.r,
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.wifi_off_rounded,
                                          color:
                                              Theme.of(
                                                    Get.context!,
                                                  ).brightness ==
                                                  Brightness.dark
                                              ? Colors.white
                                              : Colors.black,
                                        ),
                                        SizedBox(width: 12.w),
                                        Text(
                                          "Go Offline",
                                          style: AppTypography.button(
                                            Theme.of(Get.context!).brightness ==
                                                    Brightness.dark
                                                ? Colors.white
                                                : Colors.black,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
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
        ),
      ],
    );
  }

  Widget _buildOptionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GlassContainer(
      radius: 16,
      backgroundColor: Colors.white.withValues(alpha: 0.05),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.mediumImpact();
            onTap();
          },
          borderRadius: BorderRadius.circular(16.r),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 20.h),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  color: Theme.of(Get.context!).brightness == Brightness.dark
                      ? Colors.white
                      : Colors.black,
                  size: 24.sp,
                ),
                SizedBox(width: 12.w),
                Text(
                  label,
                  style: AppTypography.button(
                    Theme.of(Get.context!).brightness == Brightness.dark
                        ? Colors.white
                        : Colors.black,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The "Driving Time" card's live countdown is a client-side extrapolation
/// (HosStatus.liveRemainingS) that needs a rebuild every second to visibly
/// tick, even though HosApi.fetch() itself is cached for 30s and doesn't
/// hit the network nearly that often. This used to live directly in
/// _HomeOptionsSheetState, whose Timer.periodic ticked every second and
/// rebuilt the ENTIRE sheet (scroll view, other cards, everything) just to
/// update this one card's text — a full-tree rebuild competing with the
/// frame a swipe gesture starts on, which is what made the sheet feel like
/// it needed a retry to scroll. Isolated here, only this small card
/// rebuilds each second; the countdown behavior is unchanged.
class _DrivingTimeCard extends StatefulWidget {
  final VoidCallback onTap;
  const _DrivingTimeCard({required this.onTap});

  @override
  State<_DrivingTimeCard> createState() => _DrivingTimeCardState();
}

class _DrivingTimeCardState extends State<_DrivingTimeCard> {
  HosStatus? _hos;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _load();
    });
  }

  Future<void> _load() async {
    final s = await HosApi.fetch();
    if (!mounted) return;
    // Even when the cached status object is unchanged (identical), the
    // extrapolated liveRemainingS/liveOnDutyS getters read a fresh
    // DateTime.now() each call — so this still needs to rebuild every
    // second to visibly tick, just scoped to this card alone now.
    setState(() => _hos = s);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The limit closest to running out: 14 h on duty, 13 h driving or 70 h
    // in 7 days (only the 14 h clock on a server without the other two).
    final h = _hos;
    final ride = h != null && h.hasDriving && hosRideActive();
    final limit = h?.bindingLimit(rideActive: ride) ?? HosLimit.onDuty;
    final frac = h == null
        ? 0.0
        : (h.usedS(limit, rideActive: ride) / h.limitOf(limit))
            .clamp(0.0, 1.0);
    return GestureDetector(
      onTap: () {
        HapticFeedback.mediumImpact();
        widget.onTap();
      },
      child: GlassContainer(
        radius: 24,
        backgroundColor: Colors.white.withValues(alpha: 0.05),
        child: Padding(
          padding: EdgeInsets.all(24.r),
          child: Column(
            children: [
              Text(
                "Driving Time",
                style: AppTypography.h3(isDark ? Colors.white : Colors.black),
              ),
              SizedBox(height: 8.h),
              Text(
                h == null
                    ? "—"
                    : "${HosApi.fmt(h.remainingOf(limit, rideActive: ride))} Remaining",
                style: AppTypography.bodyMedium(
                  isDark ? Colors.white70 : Colors.black87,
                ),
              ),
              SizedBox(height: 20.h),
              // Progress Bar
              ClipRRect(
                borderRadius: BorderRadius.circular(10.r),
                child: LinearProgressIndicator(
                  value: frac,
                  minHeight: 10,
                  backgroundColor: Colors.white10,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    h == null
                        ? RidenColors.primaryBlue
                        : (h.blockedFromNewRequests
                              ? const Color(0xFFE0263A)
                              : frac > 0.8
                              ? const Color(0xFFE0A008)
                              : const Color(0xFF0C8F63)),
                  ),
                ),
              ),
              SizedBox(height: 8.h),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "0 hrs",
                    style: AppTypography.bodySmall(
                      isDark ? Colors.white38 : Colors.black54,
                    ),
                  ),
                  Text(
                    h == null
                        ? "14 hrs"
                        : "${HosApi.hoursLabel(h.limitOf(limit)).replaceFirst(' h', '')} hrs",
                    style: AppTypography.bodySmall(
                      isDark ? Colors.white38 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
