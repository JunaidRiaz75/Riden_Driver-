import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// "Upgrade · Rider booked Riden Standard": a compact pill on a ride the
/// server matched to this driver's vehicle although the rider booked a
/// smaller class (Phase J class-upgrade fallback). It tells the driver the
/// fare is the booked class's. Renders nothing on every other ride, and on
/// servers that don't send `is_class_upgrade`.
class ClassUpgradeLabel extends StatelessWidget {
  const ClassUpgradeLabel({super.key, required this.booking});

  final BookingModel booking;

  static const Color _accent = Color(0xFF8FA3FF);

  @override
  Widget build(BuildContext context) {
    final label = booking.classUpgradeLabel;
    if (label == null) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? _accent : const Color(0xFF3F5BD9);
    return Semantics(
      label: '$label. Your earnings are for the booked class.',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
        decoration: BoxDecoration(
          color: _accent.withValues(alpha: dark ? 0.14 : 0.16),
          borderRadius: BorderRadius.circular(8.r),
          border: Border.all(color: _accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.upgrade_rounded, size: 14, color: fg),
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
