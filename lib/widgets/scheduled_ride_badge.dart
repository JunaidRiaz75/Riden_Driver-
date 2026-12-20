import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// "Scheduled · Pickup 3:40 PM": a compact pill on the offer card for a ride
/// the rider booked ahead (`scheduled_at`), so the driver knows the rider
/// expects the car at that time, not now. Renders nothing on an on-demand
/// ride, and on servers that don't send `scheduled_at`.
class ScheduledRideBadge extends StatelessWidget {
  const ScheduledRideBadge({super.key, required this.booking});

  final BookingModel booking;

  static const Color _accent = Color(0xFF8FA3FF);

  @override
  Widget build(BuildContext context) {
    final label = booking.scheduledOfferBadge;
    if (label == null) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? _accent : const Color(0xFF3F5BD9);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        key: const Key('offer-scheduled-badge'),
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
        decoration: BoxDecoration(
          color: _accent.withValues(alpha: dark ? 0.14 : 0.16),
          borderRadius: BorderRadius.circular(8.r),
          border: Border.all(color: _accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_rounded, size: 14, color: fg),
            SizedBox(width: 4.w),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  color: fg,
                  fontSize: 11.sp,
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
