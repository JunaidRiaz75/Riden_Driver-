import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/no_show.dart';
import 'package:riden_driver_app/screens/trip_issues/trip_issue_entry.dart';
import 'package:riden_driver_app/services/deadhead_advice_service.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/main_action_button.dart';
import 'package:riden_driver_app/widgets/pickup_hazard_box.dart';
import 'package:riden_driver_app/widgets/pickup_spot_details.dart';
import 'package:riden_driver_app/widgets/ride_sheet_drag_controller.dart';
import 'package:riden_driver_app/widgets/swipe_to_confirm_button.dart';
import 'package:riden_driver_app/widgets/waiting_charge_indicator.dart';

import '../chat/call_sheet.dart';
import '../chat/chat_sheet.dart';
import 'ride_detail_cards.dart';

/// Driver's "heading to pickup" sheet. Same drag/collapse behaviour as
/// before; the content now uses the shared ride cards
/// (see [ride_detail_cards.dart]) so it reads status → passenger → route
/// → quiet cancel, matching the passenger app's live-ride sheet.
class PickupDetailsSheet extends StatefulWidget {
  final VoidCallback onActionPressed;
  final VoidCallback onCancelPressed;
  final VoidCallback onEarlyDropOff;
  // The passenger reached the driver before GPS confirms proximity (the
  // normal Arrive button is still disabled). Null hides the control —
  // callers only pass it while heading to pickup; see actionButtonText.
  final VoidCallback? onEarlyPickup;
  final String actionButtonText;
  final bool isActiveRide;
  final BookingModel booking;
  // When the driver arrived at pickup (visual-only free-wait countdown);
  // null before Arrive or after Start Ride.
  final DateTime? arrivedAtPickupTime;
  // The server's `waiting_fee_started` notice ("Paid waiting started"),
  // shown in place of the local countdown once the server says it started.
  final String? waitingFeeLabel;
  // Passenger no-show link under Cancel ride: null hides it (not arrived, or
  // the server has no no-show). [noShowEnabled] is false while counting down.
  final String? noShowLabel;
  final bool noShowEnabled;
  final VoidCallback? onNoShowPressed;
  // Told when the wait countdown line (free wait / waiting fee) is on screen
  // and when it leaves: the no-show call's `countdown_shown` evidence.
  final WaitCountdownExposure? waitCountdown;
  // "Ask rider to move" (pickup_move_enabled, before Start trip): null
  // hides it.
  final VoidCallback? onAskRiderToMove;

  const PickupDetailsSheet({
    super.key,
    required this.onActionPressed,
    required this.onCancelPressed,
    required this.onEarlyDropOff,
    this.onEarlyPickup,
    required this.actionButtonText,
    required this.booking,
    this.isActiveRide = false,
    this.arrivedAtPickupTime,
    this.waitingFeeLabel,
    this.noShowLabel,
    this.noShowEnabled = true,
    this.onNoShowPressed,
    this.waitCountdown,
    this.onAskRiderToMove,
  });

  static const askRiderToMoveKey = ValueKey('pickup-ask-rider-move');

  @override
  State<PickupDetailsSheet> createState() => _PickupDetailsSheetState();
}

class _PickupDetailsSheetState extends State<PickupDetailsSheet> {
  // Collapsed = just the drag handle + the persistent action bar, so the
  // driver gets nearly the full screen of map to navigate by. Expanded =
  // the full details view.
  // +0.03 over the old 0.16: the collapsed bar now also clears the
  // home-indicator safe-area inset (see _buildPickupBottomBar), which is
  // extra height this budget didn't previously have to fit.
  // 0.24: handle + the one-line state/ETA/accessibility row + the action bar
  // with its summary line and the home-indicator inset. The old 0.19 had no
  // room for that row (it was clipped, hiding a passenger's accessibility
  // needs) and overflowed by ~5 px on phones with a home indicator.
  static const double _collapsedSize = 0.24;
  static const double _expandedSize = 0.85;
  // Below this the cards would clip against the persistent bottom bar, so
  // they're hidden rather than squeezed.
  static const double _detailsVisibleThreshold = 0.4;

  // Heading to pickup with the Early Pickup swipe showing: the collapsed bar
  // has one more row (46 + 10 gap) than [_collapsedSize] budgets for — it
  // overflowed by ~7 px. The collapsed height grows by exactly that row.
  bool get _earlyPickupRow =>
      actionButtonText == 'Heading To Your Pick Up' && onEarlyPickup != null;
  double _collapsedFor(BuildContext context) {
    if (!_earlyPickupRow) return _collapsedSize;
    final h = MediaQuery.of(context).size.height;
    return h <= 0 ? _collapsedSize : _collapsedSize + (46.h + 10.h) / h;
  }

  final _drag = RideSheetDragController(
    collapsedSize: _collapsedSize,
    expandedSize: _expandedSize,
    detailsVisibleThreshold: _detailsVisibleThreshold,
  );
  double _extent = _expandedSize;

  VoidCallback get onActionPressed => widget.onActionPressed;
  VoidCallback get onCancelPressed => widget.onCancelPressed;
  VoidCallback get onEarlyDropOff => widget.onEarlyDropOff;
  VoidCallback? get onEarlyPickup => widget.onEarlyPickup;
  String get actionButtonText => widget.actionButtonText;
  bool get isActiveRide => widget.isActiveRide;
  BookingModel get booking => widget.booking;

  @override
  void initState() {
    super.initState();
    MapCacheService().setMapSheetExtent(_extent);
    // "Plan your way back": read the trip's advice once, now that it's
    // assigned (shown on the trip panel). Fire-and-forget.
    DeadheadAdviceService.I.tripAssigned(booking.stringId ?? '');
    _drag.sheetController.addListener(() {
      if (_drag.sheetController.isAttached) {
        final extent = _drag.sheetController.size;
        setState(() => _extent = extent);
        MapCacheService().setMapSheetExtent(extent);
      }
    });
    // Peek at the full pickup/passenger details for a couple of seconds
    // right after accepting, then get out of the driver's way so the map is
    // free for navigation. Still draggable/tappable back open at any time.
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _drag.sheetController.isAttached) {
        _drag.sheetController.animateTo(
          _drag.collapsedSize,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeInOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    _drag.dispose();
    MapCacheService().setMapSheetExtent(0);
    super.dispose();
  }

  // ── state wording ───────────────────────────────────────────────────

  Color get _accent =>
      isActiveRide ? RideCardPalette.green : RideCardPalette.blueSoft;

  String get _stateTitle => isActiveRide ? 'On trip' : 'Heading to pickup';

  String _stateSubtitle(int mins) {
    final name = booking.passenger.name.trim().isEmpty
        ? 'your passenger'
        : booking.passenger.name.trim();
    if (isActiveRide) {
      return mins > 0
          ? 'Drop-off in about $mins min'
          : 'Driving $name to ${_short(booking.destinationAddress)}';
    }
    return mins > 0
        ? 'Pick up $name in about $mins min'
        : 'Pick up $name at ${booking.pickupSpot.title ?? _short(booking.pickupAddress)}';
  }

  static String _short(String address) => address.split(',').first.trim();

  @override
  Widget build(BuildContext context) {
    final showDetails = _extent > _detailsVisibleThreshold;
    _drag.collapsedSize = _collapsedFor(context);
    final p = RideCardPalette(context);
    return Stack(
      children: [
        Align(
          // Tablets: the app's centred column (utils/tablet_layout.dart).
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: TabletLayout.sheetMaxWidth(context),
            height: double.infinity,
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: DraggableScrollableSheet(
          controller: _drag.sheetController,
          initialChildSize: _expandedSize,
          minChildSize: _drag.collapsedSize,
          maxChildSize: _expandedSize,
          builder: (context, scrollController) {
            final card = Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
                boxShadow: [
                  BoxShadow(
                    offset: const Offset(0, -6),
                    blurRadius: 24.r,
                    color: const Color(0x1A000000),
                  ),
                ],
              ),
              child: Column(
                // Collapsed content is much shorter than the full drag
                // extent; hug it (min) so the card doesn't stretch into a
                // block of dead space — expanded still fills via Flexible.
                mainAxisSize: showDetails ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  _drag.dragArea(
                    context: context,
                    currentExtent: _extent,
                    // Taller invisible hit/drag area than the visible 4px
                    // pill — the pill itself is unchanged, this just makes
                    // it easier to grab without needing to hit it exactly.
                    child: Padding(
                      // 14 (not 20): with a home-indicator inset the collapsed
                      // sheet's content was ~5 px taller than the 19% of the
                      // screen it gets ("BOTTOM OVERFLOWED BY 5.3 PIXELS").
                      padding: EdgeInsets.symmetric(vertical: 14.h),
                      child: Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                            color: p.textSecondary.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(2.r),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Always keep the same Flexible+SingleChildScrollView in
                  // the tree — only its CONTENT swaps between collapsed and
                  // expanded. Removing/re-adding this scrollable tore down
                  // its scrollController every time showDetails flipped and
                  // detached the whole sheet from its controller.
                  Flexible(
                    child: SingleChildScrollView(
                      controller: scrollController,
                      padding: EdgeInsets.fromLTRB(
                        20.w,
                        0,
                        20.w,
                        showDetails ? 0 : 12.h,
                      ),
                      child: Obx(() {
                        final t = Get.find<TrackingService>();
                        final mins = t.routeDurationMin.value;
                        final km = t.routeDistanceKm.value;
                        if (showDetails) {
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              RideStatusStrip(
                                title: _stateTitle,
                                subtitle: _stateSubtitle(mins),
                                color: _accent,
                                minutes: mins,
                                km: km,
                                // Before the live route lands: the
                                // offer's driver→pickup leg (driver_offer),
                                // or nothing — never the trip distance.
                                fallbackTime: isActiveRide
                                    ? booking.destinationTime
                                    : (booking.pickupEtaLabel.isEmpty
                                          ? null
                                          : booking.pickupEtaLabel),
                                fallbackDistance: isActiveRide
                                    ? booking.destinationDistance
                                    : booking.pickupDistance,
                              ),
                              SizedBox(height: 16.h),
                              RidePassengerCard(
                                booking: booking,
                                accent: _accent,
                                unreadMessages:
                                    Get.isRegistered<BookingController>()
                                    ? Get.find<BookingController>()
                                          .unreadMessageCount
                                          .value
                                    : 0,
                                missedCalls:
                                    Get.isRegistered<BookingController>()
                                    ? Get.find<BookingController>()
                                          .missedIncomingCallCount
                                          .value
                                    : 0,
                                onChat: () => _openChat(context),
                                onCall: () {
                                  if (Get.isRegistered<BookingController>()) {
                                    Get.find<BookingController>()
                                        .markMissedCallsRead();
                                  }
                                  _showCallSheet(context);
                                },
                              ),
                              // The rider's exact pickup spot, note and
                              // who it was booked for (absent: nothing).
                              if (!isActiveRide &&
                                  (booking.pickupSpot.hasAny ||
                                      booking
                                          .pickupStopWarning
                                          .hasWarning)) ...[
                                SizedBox(height: 14.h),
                                PickupSpotCard(
                                  spot: booking.pickupSpot,
                                  address: booking.pickupAddress,
                                  stopCheck: booking.pickupStopWarning,
                                ),
                              ],
                              if (booking.ridePrefs.isNotEmpty) ...[
                                SizedBox(height: 14.h),
                                RidePreferencesCard(prefs: booking.ridePrefs),
                              ],
                              SizedBox(height: 14.h),
                              RideRouteCard(
                                booking: booking,
                                onTrip: isActiveRide,
                                accent: _accent,
                              ),
                              SizedBox(height: 18.h),
                              _secondaryActions(),
                              // Report an issue (hides itself when the
                              // server has no trip reports).
                              TripIssueEntry(booking: booking),
                              SizedBox(height: 8.h),
                            ],
                          );
                        }
                        // Collapsed: one line — state + live ETA — so the
                        // map underneath stays maximally visible.
                        final summary = mins > 0
                            ? '$mins min · ${km.toStringAsFixed(1)} km'
                            : (isActiveRide
                                  ? booking.destinationTime
                                  : booking.pickupEtaLabel);
                        return Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _accent,
                              ),
                            ),
                            SizedBox(width: 8.w),
                            Expanded(
                              child: Text(
                                _stateTitle,
                                style: GoogleFonts.poppins(
                                  color: p.textPrimary,
                                  fontSize: 15.sp,
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                            if (booking.ridePrefs.hasAccessibility) ...[
                              const AccessibilityBadge(),
                              SizedBox(width: 8.w),
                            ],
                            // Same row, no extra height: the car goes to
                            // a venue's pickup spot, or the back lane
                            // rather than the front street.
                            if (!isActiveRide &&
                                booking.pickupSpot.isSpot) ...[
                              const PickupSpotChip(compact: true),
                              SizedBox(width: 8.w),
                            ] else if (!isActiveRide &&
                                booking.pickupSpot.isBackLane) ...[
                              const BackLaneChip(compact: true),
                              SizedBox(width: 8.w),
                            ],
                            Text(
                              summary,
                              style: GoogleFonts.poppins(
                                color: _accent,
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ],
                        );
                      }),
                    ),
                  ),

                  // Bottom bar: Chat · Action Button · Call
                  // Same layout as ActiveRideSheet so communication icons
                  // are always reachable once the driver accepts a ride.
                  _buildPickupBottomBar(),
                ],
              ),
            );
            // Collapsed content is shorter than the full drag extent, so pin
            // it to the bottom of the extent — the freed-up space above
            // shows the map instead of blank background.
            return Align(alignment: Alignment.bottomCenter, child: card);
          },
        )),
          ),
        ),
      ],
    );
  }

  // ── Bottom bar (always visible) ─────────────────────────────────────

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _textSecondary =>
      _isDark ? RidenColors.textSecondary : AppColors.textLight;

  Widget _buildPickupBottomBar() {
    return Container(
      padding: EdgeInsets.fromLTRB(15.w, 8.h, 15.w, 10.h),
      decoration: BoxDecoration(
        color: context.sheetBackground,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 20.r,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      // Bottom-only: keeps this bar's own padding above as the visual gap,
      // and additionally clears the home-indicator inset on devices that
      // have one, instead of the text/buttons sitting right at its edge.
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Obx(() {
              final t = Get.find<TrackingService>();
              final mins = t.routeDurationMin.value;
              final km = t.routeDistanceKm.value;
              final arrivedAt = widget.arrivedAtPickupTime;
              // Reuses this same single-line slot instead of adding a new
              // row — the bottom bar's collapsed height is a tightly tuned
              // fixed budget (see _collapsedSize above); an extra row here
              // overflowed it by ~31px.
              final feeLabel = widget.waitingFeeLabel;
              // Waiting at the pickup: the local arrival time is known, or
              // the server says paid waiting started (after a cold resume
              // the arrival time is lost but the server's notice still
              // arrives, and must show).
              final waiting = feeLabel != null || arrivedAt != null;
              final summary = waiting
                  ? (feeLabel ?? WaitingChargeIndicator.textFor(arrivedAt!))
                  : (mins > 0
                        ? '$mins mins · ${km.toStringAsFixed(1)} km'
                        : (isActiveRide
                              ? booking.destinationTime
                              : booking.pickupEtaLabel));
              final line = Text(
                '${booking.passenger.name} · $summary',
                style: AppTypography.bodySmall(
                  waiting
                      ? (feeLabel == null &&
                                WaitingChargeIndicator.isFreeWait(arrivedAt!)
                            ? RidenColors.successGreen
                            : RidenColors.warningGold)
                      : _textSecondary,
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              );
              final exposure = widget.waitCountdown;
              return Padding(
                padding: EdgeInsets.only(bottom: 8.h),
                child: waiting && exposure != null
                    ? WaitCountdownPresence(
                        exposure: exposure,
                        rideId: booking.stringId ?? booking.id.toString(),
                        child: line,
                      )
                    : line,
              );
            }),
            // Early Pickup: the passenger reached the driver before GPS
            // confirms proximity, so the normal Arrive button below is still
            // disabled. A deliberate swipe (not a tap) since it bypasses the
            // distance check — same friction as the other manual overrides
            // on this sheet. Posts the identical "arrived" call Arrive would,
            // once it unlocks; see HomeScreen._performArrive.
            if (actionButtonText == 'Heading To Your Pick Up' &&
                onEarlyPickup != null) ...[
              SwipeToConfirmButton(
                label: 'Early Pickup',
                icon: Icons.handshake_outlined,
                color: RideCardPalette.blueSoft,
                onConfirm: onEarlyPickup!,
              ),
              SizedBox(height: 10.h),
            ],
            // Message/Call live only in the passenger card (RidePassengerCard
            // above) — this bar previously duplicated both as its own buttons.
            MainActionButton(
              text: actionButtonText,
              onTap: onActionPressed,
              isMoving: true,
              isEnabled: actionButtonText != 'Heading To Your Pick Up',
            ),
          ],
        ),
      ),
    );
  }

  Widget _secondaryActions() {
    if (isActiveRide) {
      return Row(
        children: [
          Expanded(
            child: RideOutlineButton(
              label: 'End trip early',
              icon: Icons.flag_outlined,
              color: RideCardPalette.blueSoft,
              onTap: onEarlyDropOff,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: RideOutlineButton(
              label: 'Cancel ride',
              icon: Icons.close_rounded,
              color: RideCardPalette.red,
              onTap: onCancelPressed,
            ),
          ),
        ],
      );
    }
    final askMove = widget.onAskRiderToMove;
    final cancelButton = RideOutlineButton(
      label: 'Cancel ride',
      icon: Icons.close_rounded,
      color: RideCardPalette.red,
      onTap: onCancelPressed,
    );
    final cancel = askMove == null
        ? cancelButton
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              RideOutlineButton(
                key: PickupDetailsSheet.askRiderToMoveKey,
                label: 'Ask rider to move',
                icon: Icons.wrong_location_outlined,
                // Deep amber on light sheets: #FFB020 text is too light.
                color: _isDark ? pickupWarningAmber : pickupWarningInkLight,
                onTap: askMove,
              ),
              SizedBox(height: 10.h),
              cancelButton,
            ],
          );
    final noShow = widget.noShowLabel;
    if (noShow == null) return cancel;
    final enabled = widget.noShowEnabled && widget.onNoShowPressed != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        cancel,
        // A quiet text link, not a second big button: most pickups never
        // need it.
        TextButton(
          key: const Key('pickup-no-show'),
          onPressed: enabled ? widget.onNoShowPressed : null,
          child: Text(
            noShow,
            style: GoogleFonts.poppins(
              color: _textSecondary.withValues(alpha: enabled ? 1 : 0.6),
              fontSize: 13.sp,
              fontWeight: FontWeight.w500,
              decoration: enabled
                  ? TextDecoration.underline
                  : TextDecoration.none,
              decorationColor: _textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  void _openChat(BuildContext context) {
    if (Get.isRegistered<BookingController>()) {
      Get.find<BookingController>().markMessagesRead();
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ChatSheet(
        rideId: booking.stringId ?? booking.id.toString(),
        passengerName: booking.passenger.name,
        passengerAvatar: booking.passenger.avatarUrl,
        onCallPressed: () {
          Navigator.pop(context);
          _showCallSheet(context);
        },
        onBackPressed: () => Navigator.pop(context),
      ),
    );
  }

  void _showCallSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CallSheet(
        // stringId, never the legacy int id -- that sent "0" for ObjectId rides
        // and the API answered with a 500.
        rideId: booking.stringId ?? '',
        passengerName: booking.passenger.name,
        passengerAvatar: booking.passenger.avatarUrl,
        onEndCall: () => Navigator.pop(context),
        onBackPressed: () => Navigator.pop(context),
      ),
    );
  }
}

/// Wraps the wait countdown line and reports it to [exposure]: shown once it
/// has been laid out on screen, hidden when it leaves the tree (Start Ride,
/// the ride ended, the sheet closed). This is what "the countdown was
/// visible" means for the no-show call — not the ride's status.
class WaitCountdownPresence extends StatefulWidget {
  const WaitCountdownPresence({
    super.key,
    required this.exposure,
    required this.rideId,
    required this.child,
  });

  final WaitCountdownExposure exposure;
  final String rideId;
  final Widget child;

  @override
  State<WaitCountdownPresence> createState() => _WaitCountdownPresenceState();
}

class _WaitCountdownPresenceState extends State<WaitCountdownPresence> {
  String? _reported;

  @override
  void initState() {
    super.initState();
    _reportAfterLayout();
  }

  @override
  void didUpdateWidget(WaitCountdownPresence old) {
    super.didUpdateWidget(old);
    if (old.rideId != widget.rideId || old.exposure != widget.exposure) {
      final was = _reported;
      if (was != null) old.exposure.hidden(was);
      _reported = null;
      _reportAfterLayout();
    }
  }

  void _reportAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _reported = widget.rideId;
      widget.exposure.shown(widget.rideId);
    });
  }

  @override
  void dispose() {
    final was = _reported;
    if (was != null) widget.exposure.hidden(was);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
