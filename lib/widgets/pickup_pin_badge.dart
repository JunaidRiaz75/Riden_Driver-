import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// "PIN ride": a compact pill on a ride that needs the rider's 4-digit pickup
/// code before the trip can start (`pickup_pin_required`). The driver is
/// asked for the code when they tap Start Ride.
class PickupPinBadge extends StatelessWidget {
  const PickupPinBadge({super.key});

  static const String label = 'PIN ride';
  static const Color _accent = Color(0xFF8FA3FF);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? _accent : const Color(0xFF3F5BD9);
    return Semantics(
      label: 'PIN ride. Ask the rider for their 4-digit code before you start.',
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
            Icon(Icons.pin_outlined, size: 14, color: fg),
            SizedBox(width: 4.w),
            Text(
              label,
              maxLines: 1,
              style: GoogleFonts.poppins(
                color: fg,
                fontSize: 11.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
