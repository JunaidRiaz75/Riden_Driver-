import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/widgets/class_upgrade_label.dart';
import 'package:riden_driver_app/widgets/deadhead_advice_cards.dart';
import 'package:riden_driver_app/widgets/dropoff_spot_details.dart';
import 'package:riden_driver_app/widgets/pickup_spot_details.dart';
import 'package:riden_driver_app/widgets/risk_challenge.dart';
import 'package:riden_driver_app/widgets/scheduled_ride_badge.dart';

class RequestCard extends StatelessWidget {
  final int remainingSeconds;
  final double progress;
  final BookingModel booking;

  /// The rider just changed this offer's route (`ride_offer_updated`): the
  /// card says "Route updated" and its edge lights up for a few seconds.
  final bool routeUpdated;

  const RequestCard({
    super.key,
    required this.remainingSeconds,
    required this.progress,
    required this.booking,
    this.routeUpdated = false,
  });

  static const Color _updatedAccent = Color(0xFF12C5ED);

  /// "1.8 km • 4 min" beside a header, from the server's `driver_offer`
  /// numbers; empty (hidden) when the offer doesn't carry both.
  static String _legInfo(double? km, double? mins) =>
      km != null && mins != null
          ? '${km.toStringAsFixed(1)} km • ${mins.round()} min'
          : '';

  String get _driverToPickupInfo => _legInfo(
        booking.driverOffer?.driverToPickupDistanceKm,
        booking.driverOffer?.driverToPickupDurationMin,
      );

  String get _pickupToDestInfo => _legInfo(
        booking.driverOffer?.pickupToDestinationDistanceKm,
        booking.driverOffer?.pickupToDestinationDurationMin,
      );

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Top Floating Pill (Timer)
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              // Timer Pill
              floatingPill(
                isDarkMode: isDarkMode,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.timer_outlined,
                      color: const Color(0xFF26A766),
                      size: 16.sp,
                    ),
                    SizedBox(width: 6.w),
                    Text(
                      // m:ss — "0:04", not "0:4"; a window over a minute reads "1:15".
                      '${remainingSeconds ~/ 60}:${(remainingSeconds % 60).toString().padLeft(2, '0')}',
                      style: AppTypography.bodyLarge(const Color(0xFF26A766)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 12.h),

        // Main Glass Card
        _RiskFlagged(
          booking: booking,
          child: Container(
          width: double.infinity,
          margin: EdgeInsets.symmetric(horizontal: 10.w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(40.r),
            border: Border.all(
                color: routeUpdated
                    ? _updatedAccent
                    : const Color(0xFF5B7CFA).withValues(alpha: 0.3),
                width: routeUpdated ? 2 : 1.5),
            boxShadow: [
              BoxShadow(
                color: (routeUpdated ? _updatedAccent : const Color(0xFF5B7CFA))
                    .withValues(alpha: 0.2),
                blurRadius: 15.r,
                spreadRadius: 0,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(40.r),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
              child: Container(
                color: isDarkMode
                    ? const Color(0xFF100D30).withValues(alpha: 0.85)
                    : Colors.white.withValues(alpha: 0.9),
                child: Column(
                  children: [
                    // Green Progress Bar at the very top
                    progressBar(progress),

                    // Phase J: an upgrade offer says which class the
                    // rider booked (the earning is that class's split). Nothing on
                    // any other offer.
                    if (routeUpdated)
                      Padding(
                        padding: EdgeInsets.fromLTRB(15.w, 12.h, 15.w, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _routeUpdatedPill(),
                        ),
                      ),

                    // A ride booked ahead says when the rider expects the
                    // car. Nothing on an on-demand offer.
                    if (booking.isScheduled)
                      Padding(
                        padding: EdgeInsets.fromLTRB(15.w, 12.h, 15.w, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ScheduledRideBadge(booking: booking),
                        ),
                      ),

                    if (booking.classUpgradeLabel != null)
                      Padding(
                        padding: EdgeInsets.fromLTRB(15.w, 12.h, 15.w, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ClassUpgradeLabel(booking: booking),
                        ),
                      ),

                    Padding(
                      padding: EdgeInsets.fromLTRB(15.w, 15.h, 15.w, 20.h),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Left Content: Pickup and Destination
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // The venue's name (pickup spot) or the
                                // rider's confirmed place name when the
                                // server sent one, else the address.
                                infoSection(
                                  isDarkMode: isDarkMode,
                                  header: 'Pickup',
                                  detail: _driverToPickupInfo,
                                  address: booking.pickupSpot.title ??
                                      booking.pickupAddress,
                                  maxLines: booking.pickupSpot.title == null
                                      ? null
                                      : 2,
                                ),
                                if (booking.pickupSpot.hasPlace)
                                  OfferPickupSpotLines(
                                    spot: booking.pickupSpot,
                                    address: booking.pickupAddress,
                                    isDarkMode: isDarkMode,
                                  ),
                                if (booking.stopCount > 0) ...[
                                  SizedBox(height: 12.h),
                                  _buildStops(isDarkMode),
                                ],
                                SizedBox(height: 15.h),
                                // At an airport / venue: its name, then the
                                // drop-off curb ("Departures · Level 2").
                                infoSection(
                                  isDarkMode: isDarkMode,
                                  header: 'Destination',
                                  detail: _pickupToDestInfo,
                                  address: booking.dropoffSpot.venueName ??
                                      booking.destinationAddress,
                                  maxLines: booking.dropoffSpot.venueName ==
                                          null
                                      ? null
                                      : 2,
                                ),
                                if (booking.dropoffSpot.hasAny)
                                  OfferDropoffSpotLines(
                                    spot: booking.dropoffSpot,
                                    address: booking.destinationAddress,
                                    isDarkMode: isDarkMode,
                                  ),
                              ],
                            ),
                          ),

                          SizedBox(width: 10.w), // Added small gap
                          // Right Content: Price, Rating, and Car
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                // Amount at the top right: the driver's
                                // estimated net earning, or "—" when the
                                // server sent none. Never the rider's fare
                                // (Amendment 3).
                                RichText(
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  text: TextSpan(
                                    style: GoogleFonts.poppins(
                                      fontSize: 18.sp,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    children: [
                                      TextSpan(
                                        text: booking.offerAmountLabel.replaceAll(RegExp(r'[0-9.]+'), ''),
                                        style: TextStyle(color: isDarkMode ? Colors.white : AppColors.textDark),
                                      ),
                                      TextSpan(
                                        text: booking.offerAmountLabel.replaceAll(RegExp(r'[^0-9.]+'), ''),
                                        // The earning is the one warm accent (the driver icon's orange).
                                        style: TextStyle(color: RidenColors.money(isDarkMode)),
                                      ),
                                    ],
                                  ),
                                ),
                                // Says which amount that is; after a route
                                // change, how much the estimate moved.
                                Text(
                                  routeUpdated &&
                                          booking.estimateDeltaLabel != null
                                      ? '${booking.offerAmountCaption} (${booking.estimateDeltaLabel})'
                                      : booking.offerAmountCaption,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.poppins(
                                    fontSize: 9.sp,
                                    fontWeight: FontWeight.w500,
                                    color: isDarkMode
                                        ? Colors.white.withValues(alpha: 0.6)
                                        : AppColors.textDark.withValues(alpha: 0.6),
                                  ),
                                ),
                                SizedBox(height: 4.h),
                                // Distance and time to the pickup
                                // (driver_offer), else the trip's own.
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    RichText(
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      text: TextSpan(
                                        style: GoogleFonts.poppins(
                                          fontSize: 13.sp,
                                          fontWeight: FontWeight.w500,
                                        ),
                                        children: _buildHighlightedSpans(isDarkMode, booking.offerDistanceLine),
                                      ),
                                    ),
                                    SizedBox(height: 2.h),
                                    RichText(
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      text: TextSpan(
                                        style: GoogleFonts.poppins(
                                          fontSize: 13.sp,
                                          fontWeight: FontWeight.w500,
                                        ),
                                        children: _buildHighlightedSpans(isDarkMode, booking.offerTimeLine),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 12.h),
                                // Car Pill
                                _buildCarPill(isDarkMode, booking),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // "Long drive back" advice, between the trip details and
                    // the Accept / Decline bar. Nothing until (and unless)
                    // the server's answer for this offer arrives; it never
                    // holds up the card, the timer or the buttons.
                    DeadheadOfferStrip(rideId: booking.stringId ?? ''),
                  ],
                ),
              ),
            ),
          ),
        ),
        ),
      ],
    );
  }

  /// "2 stops" and one line per stop, in order. The count alone when the
  /// server sent only `stop_count`.
  Widget _buildStops(bool isDarkMode) {
    final n = booking.stopCount;
    final ink = isDarkMode ? Colors.white : AppColors.textDark;
    return Column(
      key: const Key('offer-stops'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          n == 1 ? '1 stop' : '$n stops',
          style: AppTypography.bodyMedium(const Color(0xFF8FA3FF)),
          maxLines: 1,
        ),
        for (var i = 0; i < booking.stops.length; i++)
          Padding(
            padding: EdgeInsets.only(top: 3.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 16.r,
                  height: 16.r,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Color(0xFF5B7CFA),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 9.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(width: 6.w),
                Expanded(
                  child: Text(
                    booking.stops[i].address.isEmpty
                        ? 'Stop ${i + 1}'
                        : booking.stops[i].address,
                    style: AppTypography.bodySmall(ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _routeUpdatedPill() {
    return Container(
      key: const Key('offer-route-updated'),
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: _updatedAccent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: _updatedAccent.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.alt_route_rounded, size: 14.sp, color: _updatedAccent),
          SizedBox(width: 4.w),
          Text(
            'Route updated',
            style: GoogleFonts.poppins(
              color: _updatedAccent,
              fontSize: 11.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  /// The green countdown strip across the top of the card.
  static Widget progressBar(double progress) {
    // Ensure progress is not null and within bounds
    final safeProgress = progress.clamp(0.0, 1.0);

    return Container(
      width: double.infinity,
      height: 4.h,
      decoration: BoxDecoration(
        color: const Color(0xFF26A766).withValues(alpha: 0.1),
      ),
      child: Stack(
        children: [
          FractionallySizedBox(
            widthFactor: safeProgress,
            child: Container(
              decoration: const BoxDecoration(color: Color(0xFF26A766)),
            ),
          ),
        ],
      ),
    );
  }

  /// The small frosted pill above the card (the timer).
  static Widget floatingPill({required bool isDarkMode, required Widget child}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16.r),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
          decoration: BoxDecoration(
            color: isDarkMode
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(
              color: isDarkMode
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  /// A blue heading with the address under it (Pickup, Destination).
  static Widget infoSection({
    required bool isDarkMode,
    required String header,
    required String address,
    String? detail,
    int? maxLines,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header and the leg's "km • min" side by side; on a narrow card or
        // with large text the detail drops to its own line instead of
        // overflowing.
        Wrap(
          spacing: 8.w,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              header,
              style: AppTypography.bodyMedium(const Color(0xFF8FA3FF)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (detail != null && detail.isNotEmpty)
              Text(
                detail,
                style: AppTypography.bodySmall(
                  isDarkMode
                      ? Colors.white70
                      : AppColors.textDark.withValues(alpha: 0.7),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        SizedBox(height: 4.h),
        Text(
          address,
          style: AppTypography.bodyMedium(
            isDarkMode ? Colors.white : AppColors.textDark,
          ).copyWith(fontWeight: FontWeight.bold),
          // Show the whole address: a one-line ellipsis hid the street/area, which
          // is exactly the part a driver needs to judge a pickup. A rider's
          // place name is capped ([maxLines]); the address follows it.
          softWrap: true,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
        ),
      ],
    );
  }

  List<TextSpan> _buildHighlightedSpans(bool isDarkMode, String text) {
    final matches = RegExp(r'([0-9.]+)|([^0-9.]+)').allMatches(text);
    return matches.map((m) {
      final part = m.group(0)!;
      final isNumber = double.tryParse(part) != null;
      return TextSpan(
        text: part,
        style: TextStyle(
          color: isNumber
              ? const Color(0xFF8FA3FF)
              : (isDarkMode
                    ? Colors.white.withValues(alpha: 0.9)
                    : AppColors.textDark.withValues(alpha: 0.9)),
        ),
      );
    }).toList();
  }

  Widget _buildCarPill(bool isDarkMode, BookingModel booking) {
    final Color contentColor = isDarkMode ? Colors.white : AppColors.textDark;
    // booking.carType/carImage already resolve to the ride's real
    // product_name/product_icon_url (the passenger's actual selection) —
    // see BookingModel.fromJson.
    final carImage = booking.carImage;
    final carLabel = booking.carType;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 7.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: isDarkMode
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(
          color: isDarkMode
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (carImage.isNotEmpty)
            Image.network(
              carImage,
              width: 34.w,
              height: 30.h,
              errorBuilder: (context, error, stackTrace) => Icon(
                Icons.directions_car_filled_outlined,
                color: contentColor,
                size: 15.sp,
              ),
            )
          else
            Icon(
              Icons.directions_car_filled_outlined,
              color: contentColor,
              size: 15.sp,
            ),
          SizedBox(width: 6.w),
          Flexible(
            child: Text(
              carLabel,
              style: GoogleFonts.poppins(
                color: contentColor,
                fontSize: 8.sp,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}


/// ARSB D-4: an offer the risk engine flagged gets a small amber dot in its
/// top-right corner ("Flagged for review" on long-press). With the flag off, or
/// on any other offer, this is just [child].
class _RiskFlagged extends StatelessWidget {
  const _RiskFlagged({required this.booking, required this.child});

  final BookingModel booking;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!ArsbUiFlags.riskChallenge || !booking.risk.isFlag) return child;
    return Stack(
      children: [
        child,
        const Positioned(top: 4, right: 14, child: RiskFlagBadge()),
      ],
    );
  }
}
