import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/models/pickup_stop_check.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// Amber used for "a car may not be able to stop here" warnings.
const pickupWarningAmber = Color(0xFFFFB020);

/// Amber is too light for text on white; a deep amber reads in light mode.
const pickupWarningInkLight = Color(0xFF8A5A00);

/// The server's stop check in the pickup details box: "Pickup may be hard
/// to stop at: it's at an intersection" and, when it found one, "Safer
/// spot: Portage Ave · 40 m". Nothing when the check found no warning (a
/// clean pin, `no_road` only, or an older server).
class PickupHazardBox extends StatelessWidget {
  const PickupHazardBox({super.key, required this.check});

  static const boxKey = ValueKey('pickup-hazard-box');
  static const lineKey = ValueKey('pickup-hazard-line');
  static const safeSpotKey = ValueKey('pickup-safe-spot-line');

  final PickupStopCheck check;

  /// "Pickup may be hard to stop at: it's at an intersection".
  static String? hazardText(PickupStopCheck check) {
    final reason = check.warning?.reason;
    return reason == null ? null : 'Pickup may be hard to stop at: $reason';
  }

  /// "Safer spot: Portage Ave · 40 m" / "Safer spot: 40 m away".
  static String? safeSpotText(PickupStopCheck check) {
    final s = check.safePoint;
    return s == null ? null : 'Safer spot: ${s.label}';
  }

  @override
  Widget build(BuildContext context) {
    final text = hazardText(check);
    if (text == null) return const SizedBox.shrink();
    final p = RideCardPalette(context);
    final ink = p.dark ? pickupWarningAmber : pickupWarningInkLight;
    final safe = safeSpotText(check);
    TextStyle style(Color c, FontWeight w) => GoogleFonts.poppins(
      color: c,
      fontSize: 12.5.sp,
      height: 1.3,
      fontWeight: w,
    );
    return Container(
      key: boxKey,
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 10.h),
      decoration: BoxDecoration(
        color: pickupWarningAmber.withValues(alpha: p.dark ? 0.16 : 0.12),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: pickupWarningAmber.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            key: lineKey,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 16, color: ink),
              SizedBox(width: 6.w),
              Expanded(child: Text(text, style: style(ink, FontWeight.w600))),
            ],
          ),
          if (safe != null) ...[
            SizedBox(height: 6.h),
            Row(
              key: safeSpotKey,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.place_outlined, size: 16, color: p.textSecondary),
                SizedBox(width: 6.w),
                Expanded(
                  child: Text(
                    safe,
                    style: style(p.textPrimary, FontWeight.w500),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
