import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/passenger_ride_prefs.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/class_upgrade_label.dart';
import 'package:riden_driver_app/widgets/dropoff_spot_details.dart';
import 'package:riden_driver_app/widgets/pickup_pin_badge.dart';
import 'package:riden_driver_app/widgets/driver_avatar.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shared building blocks for the driver's two live-ride sheets
/// (arriving-at-pickup and on-trip), so both read the same way:
///
///   status strip  →  who you're picking up  →  where  →  quiet actions
///
/// The pickup sheet and the active-ride sheet used to each carry their own
/// copy of a header, passenger row, destination box and details box, with
/// slightly different spacing and a glowing red cancel button. These are
/// the single versions both now use.
class RideCardPalette {
  RideCardPalette(BuildContext context)
    : dark = Theme.of(context).brightness == Brightness.dark;

  final bool dark;

  Color get textPrimary => dark ? Colors.white : AppColors.textDark;
  Color get textSecondary =>
      dark ? RidenColors.textSecondary : AppColors.textLight;
  Color get card => dark ? const Color(0xFF1B2130) : Colors.white;
  Color get cardAlt =>
      dark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF3F5F9);
  Color get border => dark ? RidenColors.divider : AppColors.lightBorder;
  Color get line =>
      dark ? RidenColors.divider : Colors.black.withValues(alpha: 0.07);

  static const Color blue = RidenColors.primaryBlue;
  static const Color blueSoft = Color(0xFF5B7CFA);
  static const Color green = RidenColors.successGreen;
  static const Color amber = Color(0xFFF6A609);
  static const Color red = RidenColors.brandRed;
}

/// Rounded, softly-shadowed surface used by every card below.
class RideCard extends StatelessWidget {
  const RideCard({super.key, required this.child, this.padding});
  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final p = RideCardPalette(context);
    return Container(
      width: double.infinity,
      padding: padding ?? EdgeInsets.all(16.r),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(color: p.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.dark ? 0.30 : 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// "Heading to pickup · 4 min" — the state, a one-line hint and the number
/// the driver keeps glancing at, in the state's colour.
class RideStatusStrip extends StatelessWidget {
  const RideStatusStrip({
    super.key,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.minutes,
    required this.km,
    this.fallbackTime,
    this.fallbackDistance,
  });

  final String title;
  final String subtitle;
  final Color color;
  final int minutes;
  final double km;
  final String? fallbackTime;
  final String? fallbackDistance;

  @override
  Widget build(BuildContext context) {
    final p = RideCardPalette(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _PulseDot(color: color),
        SizedBox(width: 10.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  color: p.textPrimary,
                  fontSize: 19.sp,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  color: p.textSecondary,
                  fontSize: 12.sp,
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: 8.w),
        _etaBadge(p),
      ],
    );
  }

  Widget _etaBadge(RideCardPalette p) {
    final hasLive = minutes > 0;
    final big = hasLive ? '$minutes' : (fallbackTime ?? '—');
    final unit = hasLive ? ' min' : '';
    final sub = hasLive
        ? (km > 0 ? '${km.toStringAsFixed(1)} km' : null)
        : fallbackDistance;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: p.dark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(14.r),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: big,
                  style: GoogleFonts.poppins(
                    color: color,
                    fontSize: hasLive ? 22.sp : 14.sp,
                    fontWeight: FontWeight.w800,
                    height: 1,
                  ),
                ),
                TextSpan(
                  text: unit,
                  style: GoogleFonts.poppins(
                    color: color,
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (sub != null && sub.isNotEmpty)
            Text(
              sub,
              style: GoogleFonts.poppins(
                color: color.withValues(alpha: 0.85),
                fontSize: 10.5.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
    );
  }
}

/// Passenger identity with one-tap chat / call. Rating shows only when the
/// backend actually sent one.
class RidePassengerCard extends StatelessWidget {
  const RidePassengerCard({
    super.key,
    required this.booking,
    required this.onChat,
    required this.onCall,
    required this.accent,
    this.unreadMessages = 0,
    this.missedCalls = 0,
  });

  final BookingModel booking;
  final VoidCallback onChat;
  final VoidCallback onCall;
  final Color accent;
  final int unreadMessages;
  final int missedCalls;

  Future<void> _openDialPad(BuildContext context, String phone) async {
    final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.isEmpty) return;

    final launched = await launchUrl(
      Uri(scheme: 'tel', path: digits),
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open the phone dial pad')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = RideCardPalette(context);
    final passenger = booking.passenger;
    final name = passenger.name.trim().isEmpty ? 'Passenger' : passenger.name;
    final hasRating = passenger.rating > 0;
    final hasThirdPartyPhone =
        passenger.isThirdParty && passenger.phone.trim().isNotEmpty;

    return RideCard(
      padding: EdgeInsets.fromLTRB(14.w, 14.h, 14.w, 14.h),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: accent, width: 2),
            ),
            child: DriverAvatar(
              radius: 26,
              borderColor: Colors.transparent,
              borderWidth: 0,
              imageUrl: passenger.profilePicture,
              name: name,
              isDriver: false,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    color: p.textPrimary,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 2.h),
                Row(
                  children: [
                    if (hasRating) ...[
                      Icon(
                        Icons.star_rounded,
                        size: 15,
                        color: RideCardPalette.amber,
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        passenger.rating.toStringAsFixed(1),
                        style: GoogleFonts.poppins(
                          color: p.textPrimary,
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (hasThirdPartyPhone) ...[
                      if (hasRating) SizedBox(width: 8.w),
                      Semantics(
                        button: true,
                        label: 'Call $name',
                        child: Tooltip(
                          message: 'Call $name',
                          child: GestureDetector(
                            onTap: () => _openDialPad(context, passenger.phone),
                            child: Container(
                              width: 30.w,
                              height: 30.w,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: RideCardPalette.blue.withValues(
                                  alpha: p.dark ? 0.20 : 0.10,
                                ),
                              ),
                              child: Icon(
                                Icons.call_rounded,
                                color: RideCardPalette.blue,
                                size: 17,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          SizedBox(width: 8.w),
          _RoundAction(
            icon: Icons.chat_bubble_rounded,
            onTap: onChat,
            filled: false,
            badge: unreadMessages,
          ),
          SizedBox(width: 8.w),
          _RoundAction(
            icon: Icons.call_rounded,
            onTap: onCall,
            filled: true,
            badge: missedCalls,
          ),
        ],
      ),
    );
  }
}

/// What the passenger asked for, on the sheets of a ride the driver HOLDS.
///
///   * small chips for the comfort choices (cool/warm, chat/quiet, music) -
///     only for choices that were made;
///   * a separate, high-contrast "Accessibility needs" block that the driver
///     can't miss, so they can prepare (e.g. space for a wheelchair).
///
/// Draws nothing when there is nothing to say ("no preference" everywhere and
/// no accessibility needs), so callers can place it unconditionally; callers
/// that also want to skip their own spacing check `prefs.isNotEmpty`.
class RidePreferencesCard extends StatelessWidget {
  const RidePreferencesCard({super.key, required this.prefs});

  final PassengerRidePrefs prefs;

  /// Same key on every card so tests (and a screen reader's reading order)
  /// can find the blocks.
  static const comfortKey = ValueKey('ride-prefs-comfort');
  static const accessibilityKey = ValueKey('ride-prefs-accessibility');

  static IconData _icon(ComfortChip c) {
    switch ('${c.kind}:${c.value}') {
      case 'temperature:cool':
        return Icons.ac_unit_rounded;
      case 'temperature:warm':
        return Icons.wb_sunny_outlined;
      case 'conversation:chatty':
        return Icons.forum_outlined;
      case 'conversation:quiet':
        return Icons.volume_mute_rounded;
      case 'music:on':
        return Icons.music_note_rounded;
      case 'music:off':
        return Icons.music_off_rounded;
    }
    return Icons.tune_rounded;
  }

  @override
  Widget build(BuildContext context) {
    if (prefs.isEmpty) return const SizedBox.shrink();
    final p = RideCardPalette(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (prefs.hasAccessibility) _accessibility(context),
        if (prefs.hasAccessibility && prefs.hasComfort) SizedBox(height: 12.h),
        if (prefs.hasComfort)
          RideCard(
            key: comfortKey,
            padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 12.h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'RIDER PREFERENCES',
                  style: GoogleFonts.poppins(
                    color: p.textSecondary,
                    fontSize: 10.sp,
                    letterSpacing: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 8.h),
                Wrap(
                  spacing: 8.w,
                  runSpacing: 6.h,
                  children: [
                    for (final c in prefs.comfortChips)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10.w,
                          vertical: 5.h,
                        ),
                        decoration: BoxDecoration(
                          color: p.cardAlt,
                          borderRadius: BorderRadius.circular(8.r),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _icon(c),
                              size: 15,
                              color: RideCardPalette.blueSoft,
                            ),
                            SizedBox(width: 5.w),
                            Text(
                              c.label,
                              style: GoogleFonts.poppins(
                                color: p.textPrimary,
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// Solid amber with near-black text in BOTH themes: the one block on the
  /// sheet that must be seen, so it does not follow the card palette.
  Widget _accessibility(BuildContext context) {
    const bg = Color(0xFFFFE08A);
    const ink = Color(0xFF1A1300);
    const edge = RideCardPalette.amber;
    return Semantics(
      container: true,
      label:
          'Accessibility needs: ${prefs.accessibilityNeeds.map((n) => n.label).join(', ')}',
      excludeSemantics: true,
      child: Container(
        key: accessibilityKey,
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 12.h),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(color: edge, width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.accessible_rounded, size: 22, color: ink),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    'Accessibility needs',
                    style: GoogleFonts.poppins(
                      color: ink,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 8.h),
            for (final n in prefs.accessibilityNeeds)
              Padding(
                padding: EdgeInsets.only(top: 4.h),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.check_circle_rounded,
                        size: 16,
                        color: ink,
                      ),
                    ),
                    SizedBox(width: 8.w),
                    Expanded(
                      child: Text(
                        n.label,
                        style: GoogleFonts.poppins(
                          color: ink,
                          fontSize: 14.sp,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A small amber marker for the collapsed sheets ("this rider has accessibility
/// needs, expand to read them"). It says nothing about WHICH need.
class AccessibilityBadge extends StatelessWidget {
  const AccessibilityBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Rider has accessibility needs. Expand for details.',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: const BoxDecoration(
          color: Color(0xFFFFE08A),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.accessible_rounded,
          size: 16,
          color: Color(0xFF1A1300),
        ),
      ),
    );
  }
}

/// Pickup → drop-off timeline with the trip facts underneath. [onTrip]
/// moves the highlight from the pickup to the destination.
class RideRouteCard extends StatelessWidget {
  const RideRouteCard({
    super.key,
    required this.booking,
    required this.onTrip,
    required this.accent,
  });

  final BookingModel booking;
  final bool onTrip;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final p = RideCardPalette(context);
    final product = booking.carType.trim();
    final category = booking.mainCategory.trim();
    final pay = booking.paymentMethod.trim();
    final id = booking.stringId ?? booking.id.toString();
    final shortId = id.length > 6
        ? id.substring(id.length - 6).toUpperCase()
        : id;
    final routeEntries = <Widget>[
      _routeEntry(
        p,
        marker: _pickupMarker(p),
        label: 'PICKUP',
        address: booking.pickupAddress,
        highlight: !onTrip,
        hasNext: true,
        connectorKey: 'ride-route-dotted-line-0',
        // A ride booked ahead: the rider expects the car at this time,
        // not before. Gone once the trip has started.
        note: onTrip ? null : booking.scheduledPickupLine,
      ),
      for (var i = 0; i < booking.stops.length; i++)
        _routeEntry(
          p,
          marker: _stopMarker(i + 1, muted: booking.stops[i].isDone),
          label:
              'STOP ${i + 1}${booking.stops[i].isPending ? '' : ' · ${booking.stops[i].statusLabel.toUpperCase()}'}',
          address: booking.stops[i].address,
          highlight: onTrip && booking.nextStopIndex == i,
          muted: booking.stops[i].isDone,
          hasNext: true,
          connectorKey: 'ride-route-dotted-line-${i + 1}',
        ),
      _routeEntry(
        p,
        marker: SizedBox(
          key: const ValueKey('ride-route-destination-marker'),
          width: 22.w,
          height: 22.h,
          child: Center(
            child: Icon(
              Icons.flag_rounded,
              size: 19.sp,
              color: RidenColors.destinationFlagDeep,
            ),
          ),
        ),
        label: 'DROP-OFF',
        address: booking.destinationAddress,
        highlight: onTrip && booking.nextStopIndex == -1,
        hasNext: false,
        // At an airport / venue: the curb ("Departures · Level 2").
        extra: booking.dropoffSpot.hasAny
            ? RouteDropoffCurbLine(spot: booking.dropoffSpot)
            : null,
      ),
    ];

    return RideCard(
      padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...routeEntries,
          Divider(color: p.line, height: 22.h),
          // Phase J: on an upgrade ride the earning below is the booked
          // class's split; say which class that was. Nothing on any other
          // ride.
          if (booking.classUpgradeLabel != null ||
              booking.pickupPinRequired == true) ...[
            Wrap(
              spacing: 8.w,
              runSpacing: 6.h,
              children: [
                if (booking.classUpgradeLabel != null)
                  ClassUpgradeLabel(booking: booking),
                if (booking.pickupPinRequired == true) const PickupPinBadge(),
              ],
            ),
            SizedBox(height: 10.h),
          ],
          Row(
            children: [
              Expanded(
                child: _fact(
                  p,
                  Icons.route_rounded,
                  booking.destinationDistance,
                  'Distance',
                ),
              ),
              _vDivider(p),
              Expanded(
                child: _fact(
                  p,
                  Icons.schedule_rounded,
                  booking.destinationTime,
                  'Trip time',
                ),
              ),
              _vDivider(p),
              Expanded(
                // The driver's net estimate, never the rider's fare
                // (Amendment 3); "—" when the server sent none.
                child: _fact(
                  p,
                  Icons.payments_outlined,
                  booking.activeEarningLabel,
                  'Est. earnings',
                  emphasis: true,
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          Wrap(
            spacing: 8.w,
            runSpacing: 6.h,
            children: [
              if (product.isNotEmpty)
                _chip(p, Icons.directions_car_filled_rounded, product),
              if (category.isNotEmpty && category != product)
                _chip(p, Icons.category_outlined, category),
              if (booking.capacity.isNotEmpty)
                _chip(
                  p,
                  Icons.airline_seat_recline_normal_rounded,
                  '${booking.capacity} seats',
                ),
              if (pay.isNotEmpty)
                _chip(p, Icons.credit_card_rounded, _cap(pay)),
              _chip(p, Icons.tag_rounded, shortId),
            ],
          ),
        ],
      ),
    );
  }

  Widget _routeEntry(
    RideCardPalette p, {
    required Widget marker,
    required String label,
    required String address,
    required bool highlight,
    bool muted = false,
    required bool hasNext,
    String? connectorKey,
    String? note,
    Widget? extra,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22.w,
            child: Column(
              children: [
                SizedBox(
                  height: 22.h,
                  child: Center(child: marker),
                ),
                if (hasNext)
                  Expanded(
                    child: SizedBox(
                      key: connectorKey == null
                          ? null
                          : ValueKey<String>(connectorKey),
                      width: 2.w,
                      child: CustomPaint(
                        painter: _DashPainter(
                          color: p.textSecondary.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 22.h,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      style: GoogleFonts.poppins(
                        color: highlight ? accent : p.textSecondary,
                        fontSize: 10.sp,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                Text(
                  address,
                  style: GoogleFonts.poppins(
                    color: muted ? p.textSecondary : p.textPrimary,
                    fontSize: 13.5.sp,
                    height: 1.3,
                    decoration: muted ? TextDecoration.lineThrough : null,
                    fontWeight: highlight ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
                if (note != null) ...[
                  SizedBox(height: 4.h),
                  Row(
                    key: const ValueKey('ride-route-scheduled-pickup'),
                    children: [
                      Icon(Icons.event_rounded, size: 14, color: accent),
                      SizedBox(width: 4.w),
                      Flexible(
                        child: Text(
                          note,
                          style: GoogleFonts.poppins(
                            color: accent,
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                ?extra,
                if (hasNext) SizedBox(height: 14.h),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pickupMarker(RideCardPalette p) {
    return Container(
      key: const ValueKey('ride-route-pickup-marker'),
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: onTrip ? p.textSecondary.withValues(alpha: 0.5) : accent,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          if (!onTrip)
            BoxShadow(
              color: accent.withValues(alpha: 0.45),
              blurRadius: 6,
              spreadRadius: 1,
            ),
        ],
      ),
    );
  }

  Widget _stopMarker(int number, {required bool muted}) {
    final color = muted
        ? RidenColors.destinationVioletDeep.withValues(alpha: 0.45)
        : RidenColors.destinationVioletDeep;
    return SizedBox(
      key: ValueKey('ride-route-stop-marker-$number'),
      width: 20.w,
      height: 22.h,
      child: Stack(
        alignment: Alignment.center,
        children: [Icon(Icons.location_on_rounded, size: 22.sp, color: color)],
      ),
    );
  }

  Widget _fact(
    RideCardPalette p,
    IconData icon,
    String value,
    String label, {
    bool emphasis = false,
  }) {
    return Column(
      children: [
        Icon(
          icon,
          size: 16,
          color: emphasis ? RideCardPalette.blueSoft : p.textSecondary,
        ),
        SizedBox(height: 4.h),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(
            color: emphasis ? RideCardPalette.blueSoft : p.textPrimary,
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          label,
          style: GoogleFonts.poppins(color: p.textSecondary, fontSize: 10.5.sp),
        ),
      ],
    );
  }

  Widget _vDivider(RideCardPalette p) =>
      Container(width: 1, height: 36.h, color: p.line);

  Widget _chip(RideCardPalette p, IconData icon, String label) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: p.cardAlt,
        borderRadius: BorderRadius.circular(6.r),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: p.textSecondary),
          SizedBox(width: 4.w),
          Text(
            label,
            style: GoogleFonts.poppins(
              color: p.textSecondary,
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  static String _cap(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();
}

/// Quiet outlined secondary action (cancel / end early). Neither is what
/// the driver is on this screen to do, so they no longer glow red.
class RideOutlineButton extends StatelessWidget {
  const RideOutlineButton({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = RideCardPalette(context);
    return GestureDetector(
      onTap: () {
        HapticFeedback.mediumImpact();
        onTap();
      },
      child: Container(
        height: 50.h,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: p.dark ? 0.14 : 0.07),
          borderRadius: BorderRadius.circular(14.r),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: color),
            SizedBox(width: 6.w),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  color: color,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.onTap,
    required this.filled,
    this.badge = 0,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool filled;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final p = RideCardPalette(context);
    const blue = RideCardPalette.blue;
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 44.w,
            height: 44.w,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: filled
                  ? blue
                  : blue.withValues(alpha: p.dark ? 0.18 : 0.10),
              boxShadow: filled
                  ? [
                      BoxShadow(
                        color: blue.withValues(alpha: 0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 5),
                      ),
                    ]
                  : null,
            ),
            child: Icon(icon, color: filled ? Colors.white : blue, size: 20),
          ),
          if (badge > 0)
            Positioned(
              top: -3,
              right: -3,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.h),
                constraints: BoxConstraints(minWidth: 18.w),
                decoration: BoxDecoration(
                  color: RideCardPalette.red,
                  borderRadius: BorderRadius.circular(9.r),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text(
                  badge > 9 ? '9+' : '$badge',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 10.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color});
  final Color color;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    return SizedBox(
      width: 22,
      height: 22,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = reduce ? 0.0 : _c.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 10 + 12 * t,
                height: 10 + 12 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: (1 - t) * 0.35),
                ),
              ),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  _DashPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    const dash = 4.0, gap = 4.0;
    double y = 0;
    final x = size.width / 2;
    while (y < size.height) {
      canvas.drawLine(
        Offset(x, y),
        Offset(x, min(y + dash, size.height)),
        paint,
      );
      y += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashPainter old) => old.color != color;
}
