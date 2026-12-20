import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/widgets/ai_status_pill.dart';
import 'package:riden_driver_app/widgets/matching_hints_overlay.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'online_header.dart';
import 'greeting_card.dart';
import 'main_action_button.dart';
import 'glass_container.dart';
import 'request_card.dart';

class OfflineOverlay extends StatelessWidget {
  final String name;
  final VoidCallback onGoOnline;
  final VoidCallback onHome;
  final VoidCallback onMenu;

  /// A Go Online attempt is in flight: the button dims and
  /// ignores taps, so a double tap can't start a second attempt.
  final bool isGoingOnline;

  const OfflineOverlay({
    super.key,
    required this.name,
    required this.onGoOnline,
    required this.onHome,
    required this.onMenu,
    this.isGoingOnline = false,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: 130,
          left: 20 + MediaQuery.paddingOf(context).left,
          right: 20 + MediaQuery.paddingOf(context).right,
          child: GreetingCard(name: name),
        ),
        Positioned(
          bottom: _barBottom(context),
          left: 15 + MediaQuery.paddingOf(context).left,
          right: 15 + MediaQuery.paddingOf(context).right,
          child: _BottomActionBar(
            onHome: onHome,
            onMenu: onMenu,
            actionButton: MainActionButton(
              text: 'Go Online',
              onTap: onGoOnline,
              isOffline: true,
              isEnabled: !isGoingOnline,
              isLoading: isGoingOnline,
            ),
          ),
        ),
      ],
    );
  }
}

class OnlineOverlay extends StatelessWidget {
  final VoidCallback onAction;
  final VoidCallback onHome;
  final VoidCallback onMenu;
  final VoidCallback onNotificationTap;
  final VoidCallback onHeaderTap;
  final bool isHeaderExpanded;
  final VoidCallback onSeeMoreDetails;

  const OnlineOverlay({
    super.key, 
    required this.onAction,
    required this.onHome,
    required this.onMenu,
    required this.onNotificationTap,
    required this.onHeaderTap,
    required this.isHeaderExpanded,
    required this.onSeeMoreDetails,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: isHeaderExpanded ? MediaQuery.of(context).padding.top + 16 : 50,
          left: 20 + MediaQuery.paddingOf(context).left,
          right: 20 + MediaQuery.paddingOf(context).right,
          child: Obx(() {
            final ec = Get.find<EarningController>();
            return OnlineHeader(
              income: ec.formattedTodayEarning,
              todayEarnings: ec.formattedTodayEarning,
              incomeValue: ec.todayEarning.value,
              incomeFormat: ec.formatAmount,
              ridesComplete: ec.todayRides.value.toString(),
              lastRideEarnings: ec.formattedLastRideEarning,
              lastRideTime: ec.formattedLastRideAt,
              weeklyEarnings: ec.formattedWeeklyEarning,
              earningsHidden: ec.earningsHidden.value,
              onToggleVisibility: ec.toggleEarningsVisibility,
              onNotificationPressed: onNotificationTap,
              onTap: onHeaderTap,
              isExpanded: isHeaderExpanded,
              onSeeMoreDetails: onSeeMoreDetails,
            );
          }),
        ),
        // ARSB D-1: the AI-supervision pill under the header (flag off = not
        // in the tree, and no request is made).
        if (ArsbUiFlags.aiStatusIndicator && !isHeaderExpanded)
          Positioned(
            top: 104,
            left: MediaQuery.paddingOf(context).left,
            right: MediaQuery.paddingOf(context).right,
            child: Center(child: AiStatusPill()),
          ),
        // ARSB D-6: matching hints above the forecast card and the bottom bar
        // (flag off = not in the tree, no polling).
        if (ArsbUiFlags.matchingHints)
          Positioned(
            left: 15 + MediaQuery.paddingOf(context).left,
            right: 15 + MediaQuery.paddingOf(context).right,
            bottom: 168,
            child: MatchingHintsOverlay(),
          ),
        Positioned(
          bottom: _barBottom(context),
          left: 15 + MediaQuery.paddingOf(context).left,
          right: 15 + MediaQuery.paddingOf(context).right,
          child: _BottomActionBar(
            onHome: onHome,
            onMenu: onMenu,
            actionButton: _LiveStatusButton(
              baseLabel: "You're Online",
              onTap: onAction,
              isOnline: true,
            ),
          ),
        ),
      ],
    );
  }
}

/// A status pill with a breathing dot — like iOS's camera/screen-recording
/// indicator — so the driver can tell at a glance that this bar is live,
/// without a ticking clock cluttering the label.
class _LiveStatusButton extends StatelessWidget {
  const _LiveStatusButton({
    required this.baseLabel,
    required this.onTap,
    this.isOnline = false,
  });
  final String baseLabel;
  final VoidCallback onTap;
  // "You're Online" gets its own dedicated colour treatment, distinct from
  // "Searching for rides" (isMoving) below — they used to share the same
  // isMoving styling, which meant MainActionButton's isOnline branch was
  // never actually reachable.
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    return MainActionButton(
      text: baseLabel,
      onTap: onTap,
      isOnline: isOnline,
      isMoving: !isOnline,
      showLiveDot: true,
    );
  }
}

class MovingOverlay extends StatelessWidget {
  final VoidCallback onAction;
  final VoidCallback onHome;
  final VoidCallback onMenu;
  final VoidCallback onNotificationTap;
  final VoidCallback onHeaderTap;
  final bool isHeaderExpanded;
  final VoidCallback onSeeMoreDetails;

  const MovingOverlay({
    super.key, 
    required this.onAction,
    required this.onHome,
    required this.onMenu,
    required this.onNotificationTap,
    required this.onHeaderTap,
    required this.isHeaderExpanded,
    required this.onSeeMoreDetails,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: isHeaderExpanded ? MediaQuery.of(context).padding.top + 16 : 50,
          left: 20 + MediaQuery.paddingOf(context).left,
          right: 20 + MediaQuery.paddingOf(context).right,
          child: Obx(() {
            final ec = Get.find<EarningController>();
            return OnlineHeader(
              income: ec.formattedTodayEarning,
              todayEarnings: ec.formattedTodayEarning,
              incomeValue: ec.todayEarning.value,
              incomeFormat: ec.formatAmount,
              ridesComplete: ec.todayRides.value.toString(),
              lastRideEarnings: ec.formattedLastRideEarning,
              lastRideTime: ec.formattedLastRideAt,
              weeklyEarnings: ec.formattedWeeklyEarning,
              earningsHidden: ec.earningsHidden.value,
              onToggleVisibility: ec.toggleEarningsVisibility,
              onNotificationPressed: onNotificationTap,
              onTap: onHeaderTap,
              isExpanded: isHeaderExpanded,
              onSeeMoreDetails: onSeeMoreDetails,
            );
          }),
        ),
        // ARSB D-1: the AI-supervision pill under the header (flag off = not
        // in the tree, and no request is made).
        if (ArsbUiFlags.aiStatusIndicator && !isHeaderExpanded)
          Positioned(
            top: 104,
            left: MediaQuery.paddingOf(context).left,
            right: MediaQuery.paddingOf(context).right,
            child: Center(child: AiStatusPill()),
          ),
        // ARSB D-6: matching hints above the forecast card and the bottom bar
        // (flag off = not in the tree, no polling).
        if (ArsbUiFlags.matchingHints)
          Positioned(
            left: 15 + MediaQuery.paddingOf(context).left,
            right: 15 + MediaQuery.paddingOf(context).right,
            bottom: 168,
            child: MatchingHintsOverlay(),
          ),
        Positioned(
          bottom: _barBottom(context),
          left: 15 + MediaQuery.paddingOf(context).left,
          right: 15 + MediaQuery.paddingOf(context).right,
          child: _BottomActionBar(
            onHome: onHome,
            onMenu: onMenu,
            actionButton: _LiveStatusButton(
              baseLabel: 'Searching for rides',
              onTap: onAction,
            ),
          ),
        ),
      ],
    );
  }
}

class RequestingOverlay extends StatelessWidget {
  final VoidCallback onAccept;
  // Null while isAccepting is true — Decline is disabled during the
  // in-flight Accept call so the two can't race each other.
  final VoidCallback? onDecline;
  final int remainingSeconds;
  final double progress;
  final VoidCallback onHome;
  final VoidCallback onMenu;
  final BookingModel booking;
  // True while acceptAvailableRide() is awaiting the backend — shows a
  // loading spinner on Accept and disables both Accept and Decline.
  final bool isAccepting;
  // The rider just changed this offer's route ("Route updated" on the card).
  final bool routeUpdated;

  const RequestingOverlay({
    super.key,
    required this.onAccept,
    required this.onDecline,
    required this.onHome,
    required this.onMenu,
    required this.remainingSeconds,
    required this.progress,
    required this.booking,
    this.isAccepting = false,
    this.routeUpdated = false,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Top Right Close Button
        Positioned(
          top: 20,
          right: 20,
          child: SafeArea(
            child: GestureDetector(
              onTap: onDecline == null
                  ? null
                  : () {
                      HapticFeedback.mediumImpact();
                      onDecline!();
                    },
              child: Opacity(
                opacity: isAccepting ? 0.45 : 1.0,
                child: Container(
                  width: 35,
                  height: 35,
                  decoration: BoxDecoration(
                    color: RidenColors.containerGray,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.close, color: RidenColors.textPrimary, size: 24.sp),
                ),
              ),
            ),
          ),
        ),

        Positioned(
          bottom: 130,
          left: 15 + MediaQuery.paddingOf(context).left,
          right: 15 + MediaQuery.paddingOf(context).right,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RequestCard(
                remainingSeconds: remainingSeconds,
                progress: progress,
                booking: booking,
                routeUpdated: routeUpdated,
              ),
            ],
          ),
        ),
        Positioned(
          bottom: _barBottom(context),
          left: 15 + MediaQuery.paddingOf(context).left,
          right: 15 + MediaQuery.paddingOf(context).right,
          child: _BottomActionBar(
            onHome: onHome,
            onMenu: onMenu,
            actionButton: MainActionButton(
              text: 'Accept',
              onTap: onAccept,
              isRequesting: true,
              isLoading: isAccepting,
            ),
          ),
        ),
      ],
    );
  }
}

// The Mapbox logo sits at `MediaQuery.paddingOf(context).bottom + 4` (see
// home.dart's ornamentBottomMargin for the offline/online/moving states) —
// close to the screen edge, and deliberately never pushed any higher. The
// Home/Go-Online bar is positioned *relative to that same point* instead of
// its own fixed number, so it always clears the logo by a fixed gap (and the
// logo itself never has to move) on every iPhone, regardless of its safe-area
// inset.
const double kLogoGapAboveOrnament = 20;

double _barBottom(BuildContext context) {
  final bottomSafe = MediaQuery.paddingOf(context).bottom;
  return bottomSafe + kLogoGapAboveOrnament;
}

class _BottomActionBar extends StatelessWidget {
  final Widget actionButton;
  final VoidCallback? onHome;
  final VoidCallback? onMenu;

  const _BottomActionBar({
    required this.actionButton,
    this.onHome,
    this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _CircularButton(icon: Icons.home_rounded, onTap: onHome),
        SizedBox(width: 15.w),
        Expanded(child: actionButton),
        SizedBox(width: 15.w),
        _CircularButton(icon: Icons.list_rounded, onTap: onMenu),
      ],
    );
  }
}

class _CircularButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _CircularButton({required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              onTap!();
            },
      child: GlassContainer(
        width: 48,
        height: 48,
        radius: 24,
        backgroundColor: Colors.white.withValues(alpha: 0.1),
        borderColor: RidenColors.divider,
        child: Icon(icon, color: RidenColors.primaryBlue, size: 28.sp),
      ),
    );
  }
}
