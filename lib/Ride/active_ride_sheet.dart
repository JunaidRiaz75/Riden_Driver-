import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/services/deadhead_advice_service.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/widgets/deadhead_advice_cards.dart';
import 'package:riden_driver_app/widgets/dropoff_spot_details.dart';
import 'package:riden_driver_app/widgets/ride_sheet_drag_controller.dart';
import 'ride_detail_cards.dart';
import 'package:riden_driver_app/screens/trip_issues/trip_issue_entry.dart';
import 'package:riden_driver_app/widgets/main_action_button.dart';
import 'package:riden_driver_app/chat/chat_sheet.dart';
import 'package:riden_driver_app/chat/call_sheet.dart';

class ActiveRideSheet extends StatefulWidget {
  final BookingModel booking;
  final VoidCallback onCancelRide;
  final VoidCallback onEarlyDropOff;
  final VoidCallback onDropOff;
  final Future<void> Function()? onIssueReported;

  /// When set, the main button shows this text and calls [onActionPressed]
  /// instead of the built-in "Drop Off Complete" flow — used while the
  /// passenger's extra stops are being visited.
  final String? actionText;
  final VoidCallback? onActionPressed;

  /// "Skip stop N": set while the next stop hasn't been reached (the driver
  /// picks a reason; the rider is told). Null hides it.
  final VoidCallback? onSkipStop;

  const ActiveRideSheet({
    super.key,
    required this.booking,
    required this.onCancelRide,
    required this.onEarlyDropOff,
    required this.onDropOff,
    this.onIssueReported,
    this.actionText,
    this.onActionPressed,
    this.onSkipStop,
  });

  @override
  State<ActiveRideSheet> createState() => _ActiveRideSheetState();
}

class _ActiveRideSheetState extends State<ActiveRideSheet> {
  // Collapsed = just the drag handle + the always-visible info/action bar,
  // so the driver gets nearly the full screen of map to navigate by.
  // Expanded = the full passenger/destination/details card stack.
  // +0.03 over the old 0.16: the collapsed bar now also clears the
  // home-indicator safe-area inset (see _buildActiveRideBottomBar), which
  // is extra height this budget didn't previously have to fit.
  // 0.24: handle + the one-line state/ETA/accessibility row + the action bar
  // with its summary line and the home-indicator inset. The old 0.19 had no
  // room for that row (it was clipped, hiding a passenger's accessibility
  // needs) and overflowed by ~5 px on phones with a home indicator.
  static const double _collapsedSize = 0.24;
  static const double _expandedSize = 0.80;
  static const double _detailsVisibleThreshold = 0.4;

  final _drag = RideSheetDragController(
    collapsedSize: _collapsedSize,
    expandedSize: _expandedSize,
    detailsVisibleThreshold: _detailsVisibleThreshold,
  );
  double _extent = 0.45;
  String _actionButtonText = "Navigating To Drop Off";
  late final Worker _phaseWorker;

  BookingController get _bookingController => Get.find<BookingController>();

  // Theme-aware colors: black text + white card in the light (white) theme,
  // dark palette in the dark theme. Matches the registration/compliance sheets.
  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _textSecondary =>
      _isDark ? RidenColors.textSecondary : AppColors.textLight;
  Color get _handleColor => _textSecondary.withValues(alpha: 0.5);

  @override
  void initState() {
    super.initState();
    MapCacheService().setMapSheetExtent(_extent);
    // "Plan your way back": the trip started, so its advice is read (or,
    // if it was read at accept, refreshed) once. Fire-and-forget.
    DeadheadAdviceService.I.tripStarted(widget.booking.stringId ?? '');
    // "Drop Off Complete" unlocks on real proximity to the destination
    // (TrackingService.reachedDropoff, or phase 'COMPLETED' in simulated
    // mode), not a flat timer.
    final tracking = Get.find<TrackingService>();
    bool reached() =>
        tracking.reachedDropoff.value || tracking.phase.value == 'COMPLETED';
    if (reached()) {
      _actionButtonText = "Drop Off Complete";
    }
    _phaseWorker = everAll([tracking.phase, tracking.reachedDropoff], (_) {
      if (mounted && reached() && _actionButtonText != "Drop Off Complete") {
        setState(() => _actionButtonText = "Drop Off Complete");
      }
    });
    _drag.sheetController.addListener(() {
      if (_drag.sheetController.isAttached) {
        final extent = _drag.sheetController.size;
        setState(() => _extent = extent);
        MapCacheService().setMapSheetExtent(extent);
      }
    });
    // Same peek-then-collapse pattern as the arriving-at-pickup sheet: show
    // the full passenger/destination details for a couple of seconds right
    // after pickup, then collapse to the info bar for map-focused
    // navigation. Draggable/tappable back open any time mid-trip.
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _drag.sheetController.isAttached) {
        _drag.sheetController.animateTo(
          _collapsedSize,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeInOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    _phaseWorker.dispose();
    _drag.dispose();
    MapCacheService().setMapSheetExtent(0);
    super.dispose();
  }

  void _openChat(BuildContext context) {
    _bookingController.markMessagesRead();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ChatSheet(
        // stringId only. Falling back to the legacy int id sent "0" for any
        // ObjectId-based ride, which the API rejects with a 500.
        rideId: widget.booking.stringId ?? '',
        passengerName: widget.booking.passenger.name,
        passengerAvatar: widget.booking.passenger.avatarUrl,
        onCallPressed: () {
          Navigator.pop(context);
          _showCallSheet(context);
        },
        onBackPressed: () => Navigator.pop(context),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showDetails = _extent > _detailsVisibleThreshold;
    return Stack(
      children: [
        // Standardized Responsive Draggable Sheet Overlay — peeks at full
        // details for a couple of seconds then auto-collapses to a compact
        // bar so the map (and its pickup->destination polyline) stays
        // visible; drag or tap the handle to re-expand at any time.
        Align(
          // Tablets: the app's centred column (utils/tablet_layout.dart).
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: TabletLayout.sheetMaxWidth(context),
            height: double.infinity,
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: DraggableScrollableSheet(
          controller: _drag.sheetController,
          initialChildSize: 0.45,
          minChildSize: _collapsedSize,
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
                    offset: Offset(-2, 4),
                    blurRadius: 10.r,
                    color: Color(0x0D919191),
                  ),
                  BoxShadow(
                    offset: Offset(-7, 17),
                    blurRadius: 18.r,
                    color: Color(0x0A919191),
                  ),
                  BoxShadow(
                    offset: Offset(-15, 37),
                    blurRadius: 24.r,
                    color: Color(0x08919191),
                  ),
                  BoxShadow(
                    offset: Offset(0, 4),
                    blurRadius: 4.r,
                    color: Color(0x40FFFFFF),
                  ),
                  BoxShadow(
                    offset: Offset(0, -5),
                    blurRadius: 4.r,
                    color: Color(0x40FFFFFF),
                  ),
                ],
              ),
              child: Column(
                // Collapsed content is much shorter than the full drag
                // extent; hug it (min) so the card doesn't stretch into a
                // block of dead space — expanded still fills via Flexible.
                mainAxisSize: showDetails ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  // Drag Handle — tap to snap collapsed/expanded, or drag it
                  // up/down to freely resize the sheet, snapping to whichever
                  // end is closer on release.
                  _drag.dragArea(
                    context: context,
                    currentExtent: _extent,
                    // Taller invisible hit/drag area than the visible 4px
                    // pill — the pill itself is unchanged, this just makes
                    // it easier to grab without needing to hit it exactly.
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 14.h),
                      child: Center(
                        child: Container(
                          width: 48,
                          height: 4,
                          decoration: BoxDecoration(
                            color: _handleColor,
                            borderRadius: BorderRadius.circular(2.r),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Always keep the same Flexible+SingleChildScrollView in
                  // the tree — only its CONTENT swaps (full details vs
                  // nothing) between expanded and collapsed. Removing/
                  // re-adding this scrollable tore down its scrollController
                  // every time showDetails flipped, which — confirmed via
                  // device logs on the sibling PickupDetailsSheet, same
                  // pattern — detached the whole sheet from its
                  // DraggableScrollableController the instant the collapse
                  // animation crossed the threshold, permanently breaking
                  // drag/tap on the handle until the next full remount.
                  Flexible(
                    child: SingleChildScrollView(
                      controller: scrollController,
                      padding: EdgeInsets.symmetric(horizontal: 20.w),
                      child: showDetails
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Header
                                _buildHeader(),

                                // "Plan your way back" (collapsed; tap to
                                // open). Nothing unless the server has
                                // advice with places for this trip.
                                DeadheadPlanCard(
                                  rideId: widget.booking.stringId ?? '',
                                  padding: EdgeInsets.only(top: 14.h),
                                ),

                                SizedBox(height: 20.h),

                                // Passenger Info Card
                                _buildPassengerCard(),

                                // The drop-off curb at an airport / venue
                                // (venue, "Departures · Level 2", where to
                                // stop); nothing anywhere else.
                                if (widget.booking.dropoffSpot.hasAny) ...[
                                  SizedBox(height: 14.h),
                                  DropoffSpotCard(
                                    spot: widget.booking.dropoffSpot,
                                    address: widget.booking.destinationAddress,
                                  ),
                                ],

                                // What the rider asked for (comfort chips +
                                // accessibility needs); nothing when unset.
                                if (widget.booking.ridePrefs.isNotEmpty) ...[
                                  SizedBox(height: 14.h),
                                  RidePreferencesCard(
                                    prefs: widget.booking.ridePrefs,
                                  ),
                                ],

                                SizedBox(height: 16.h),

                                // Route + trip facts card
                                _buildDestinationCard(),

                                SizedBox(height: 18.h),

                                // Skip the next stop (not reached yet).
                                if (widget.onSkipStop != null) ...[
                                  RideOutlineButton(
                                    key: const Key('skip-stop'),
                                    label:
                                        'Skip stop ${widget.booking.nextStopIndex + 1}',
                                    icon: Icons.redo_rounded,
                                    color: RideCardPalette.amber,
                                    onTap: widget.onSkipStop!,
                                  ),
                                  SizedBox(height: 12.h),
                                ],

                                // Action Buttons (Early Drop Off & Cancel)
                                _buildActionButtons(),

                                // Report an issue (hides itself when the
                                // server has no trip reports).
                                SizedBox(height: 4.h),
                                TripIssueEntry(
                                  booking: widget.booking,
                                  onReported: widget.onIssueReported,
                                ),

                                SizedBox(height: 12.h),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),

                  // Fixed bottom bar — keeps ETA/distance and chat access
                  // visible at all times (even fully collapsed for map-only
                  // navigation). Home/Menu are hidden during an active ride
                  // since they're not relevant mid-trip; the chat icon
                  // (with an unread badge) takes their place.
                  _buildActiveRideBottomBar(),
                ],
              ),
            );
            // Collapsed content is shorter than the full drag extent, so pin
            // it to the bottom of the extent — the freed-up space above
            // shows the map instead of blank background. Unconditional now:
            // Align around an already-full-size child is a no-op, and
            // keeping the returned tree shape identical either way avoids
            // any further structural swap at this level.
            return Align(alignment: Alignment.bottomCenter, child: card);
          },
        )),
          ),
        ),
      ],
    );
  }

  Widget _buildActiveRideBottomBar() {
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
              final summary = mins > 0
                  ? '$mins mins left · ${km.toStringAsFixed(1)} km'
                  : '${widget.booking.destinationTime} · ${widget.booking.destinationDistance}';
              return Padding(
                padding: EdgeInsets.only(bottom: 8.h),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (widget.booking.ridePrefs.hasAccessibility) ...[
                      const AccessibilityBadge(),
                      SizedBox(width: 8.w),
                    ],
                    Flexible(
                      child: Text(
                        '${widget.booking.passenger.name} · $summary',
                        style: AppTypography.bodySmall(_textSecondary),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                  ],
                ),
              );
            }),
            // Message/Call live only in the passenger card (_buildPassengerCard)
            // — this bar previously duplicated both as its own buttons here.
            MainActionButton(
              text: widget.actionText ?? _actionButtonText,
              onTap: widget.actionText != null
                  ? (widget.onActionPressed ?? () {})
                  : (_actionButtonText == "Drop Off Complete"
                        ? widget.onDropOff
                        : () {}),
              isMoving: true,
              // Stays visually dimmed/disabled — not just a silent no-op —
              // while "Navigating To Drop Off" is showing, i.e. before the
              // driver is actually near the destination. Without this it
              // looked identical to a working button that simply did
              // nothing when tapped.
              isEnabled:
                  widget.actionText != null ||
                  _actionButtonText == "Drop Off Complete",
            ),
          ],
        ),
      ),
    );
  }

  // ── state wording ───────────────────────────────────────────────────

  static const Color _accent = RideCardPalette.green;

  String _subtitle(int mins) {
    final name = widget.booking.passenger.name.trim().isEmpty
        ? 'your passenger'
        : widget.booking.passenger.name.trim();
    // At an airport / venue the curb ("Departures · Level 2") says more
    // than the address.
    final dest =
        widget.booking.dropoffSpot.spotLine ??
        widget.booking.destinationAddress.split(',').first.trim();
    final destination = dest.isEmpty ? 'the destination' : dest;
    return mins > 0
        ? 'Drop-off in about $mins min · $destination'
        : 'Driving $name to $destination';
  }

  Widget _buildHeader() {
    return Obx(() {
      final t = Get.find<TrackingService>();
      return RideStatusStrip(
        title: 'On trip',
        subtitle: _subtitle(t.routeDurationMin.value),
        color: _accent,
        minutes: t.routeDurationMin.value,
        km: t.routeDistanceKm.value,
        fallbackTime: widget.booking.destinationTime,
        fallbackDistance: widget.booking.destinationDistance,
      );
    });
  }

  Widget _buildPassengerCard() {
    return Obx(
      () => RidePassengerCard(
        booking: widget.booking,
        accent: _accent,
        unreadMessages: _bookingController.unreadMessageCount.value,
        missedCalls: _bookingController.missedIncomingCallCount.value,
        onChat: () => _openChat(context),
        onCall: () {
          _bookingController.markMissedCallsRead();
          _showCallSheet(context);
        },
      ),
    );
  }

  void _showCallSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => CallSheet(
        // stringId only. Falling back to the legacy int id sent "0" for any
        // ObjectId-based ride, which the API rejects with a 500.
        rideId: widget.booking.stringId ?? '',
        passengerName: widget.booking.passenger.name,
        passengerAvatar: widget.booking.passenger.avatarUrl,
        onEndCall: () => Navigator.pop(context),
        onBackPressed: () => Navigator.pop(context),
      ),
    );
  }

  Widget _buildDestinationCard() {
    return RideRouteCard(
      booking: widget.booking,
      onTrip: true,
      accent: _accent,
    );
  }

  Widget _buildActionButtons() {
    return Row(
      children: [
        Expanded(
          child: RideOutlineButton(
            label: 'End trip early',
            icon: Icons.flag_outlined,
            color: RideCardPalette.blueSoft,
            onTap: widget.onEarlyDropOff,
          ),
        ),
        SizedBox(width: 12.w),
        Expanded(
          child: RideOutlineButton(
            label: 'Cancel ride',
            icon: Icons.close_rounded,
            color: RideCardPalette.red,
            onTap: widget.onCancelRide,
          ),
        ),
      ],
    );
  }
}
