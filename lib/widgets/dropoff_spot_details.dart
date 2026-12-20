import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/models/dropoff_spot.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/pickup_spot_details.dart';

/// The drop-off curb at an airport / busy venue on the driver's screens: the
/// "Drop-off curb" chip with the curb's name and level ("Departures ·
/// Level 2") and the ops-written instructions. The drop-off point itself is
/// already the curb (navigation targets it); this only names it. Everything
/// draws only when the server sent it, so with an older server, or a
/// drop-off that is not at a venue, nothing here shows.

/// Orange (the destination flag's colour) "Drop-off curb" chip, the
/// drop-off twin of the teal "Pickup spot" chip.
class DropoffSpotChip extends StatelessWidget {
  const DropoffSpotChip({super.key, this.compact = false});

  static const chipKey = ValueKey('dropoff-spot-chip');

  final bool compact;

  @override
  Widget build(BuildContext context) => SpotChip(
    key: chipKey,
    label: 'Drop-off curb',
    semantics: 'Drop-off at a named curb',
    icon: Icons.flag_rounded,
    accent: RidenColors.destinationFlagDeep,
    lightInk: dropoffInkLight,
    compact: compact,
  );
}

/// The flag orange is too light for text on white; this deep orange reads
/// in light mode.
const dropoffInkLight = Color(0xFFB4470C);

/// Chip + "Departures · Level 2" (the venue's name when no curb is named).
Widget? _curbRow(DropoffSpot spot, Color ink, {required bool compact}) {
  final line = spot.spotLine ?? spot.venueName;
  if (line == null) return null;
  return Semantics(
    label: spot.label,
    excludeSemantics: true,
    child: Wrap(
      spacing: 6.w,
      runSpacing: 4.h,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DropoffSpotChip(compact: compact),
        Text(
          line,
          key: const ValueKey('dropoff-spot-line'),
          maxLines: compact ? 2 : null,
          overflow: compact ? TextOverflow.ellipsis : null,
          style: compact
              ? AppTypography.bodySmall(ink).copyWith(fontWeight: FontWeight.w600)
              : GoogleFonts.poppins(
                  color: ink,
                  fontSize: 13.5.sp,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                ),
        ),
      ],
    ),
  );
}

/// Offer card: under the destination, the full address (when the title is
/// the venue's name), the curb chip with its name and level, and the curb's
/// instructions on at most two lines.
class OfferDropoffSpotLines extends StatelessWidget {
  const OfferDropoffSpotLines({
    super.key,
    required this.spot,
    required this.address,
    required this.isDarkMode,
  });

  static const instructionsKey = ValueKey('offer-dropoff-instructions');

  final DropoffSpot spot;
  final String address;
  final bool isDarkMode;

  @override
  Widget build(BuildContext context) {
    final subdued = isDarkMode
        ? Colors.white70
        : AppColors.textDark.withValues(alpha: 0.7);
    final strong = isDarkMode ? Colors.white : AppColors.textDark;
    final addr = address.trim();
    final title = spot.venueName;
    final showAddress = title != null && addr.isNotEmpty && addr != title;
    final row = _curbRow(spot, strong, compact: true);
    final howTo = spot.spotInstructions;
    return Column(
      key: const ValueKey('offer-dropoff-spot'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (row != null) ...[SizedBox(height: 4.h), row],
        if (showAddress) ...[
          SizedBox(height: 4.h),
          Text(
            addr,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.bodySmall(subdued),
          ),
        ],
        if (howTo != null) ...[
          SizedBox(height: 5.h),
          Row(
            key: instructionsKey,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: Icon(
                  Icons.directions_car_filled_outlined,
                  size: 14,
                  color: isDarkMode
                      ? RidenColors.destinationFlagLight
                      : dropoffInkLight,
                ),
              ),
              SizedBox(width: 5.w),
              Expanded(
                child: Text(
                  howTo,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall(subdued),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Under the DROP-OFF line of the ride's route card: the curb chip with its
/// name and level. Nothing when the drop-off is not at a venue.
class RouteDropoffCurbLine extends StatelessWidget {
  const RouteDropoffCurbLine({super.key, required this.spot});

  static const lineKey = ValueKey('route-dropoff-curb');

  final DropoffSpot spot;

  @override
  Widget build(BuildContext context) {
    final p = RideCardPalette(context);
    final row = _curbRow(spot, p.textPrimary, compact: true);
    if (row == null) return const SizedBox.shrink();
    return Padding(
      key: lineKey,
      padding: EdgeInsets.only(top: 4.h),
      child: row,
    );
  }
}

/// On-trip sheet: "DROP-OFF DETAILS" with the venue's name, the address, the
/// curb chip with its name and level, and the curb's instructions in a
/// highlighted box. Draws nothing when the ride has none of it.
class DropoffSpotCard extends StatelessWidget {
  const DropoffSpotCard({super.key, required this.spot, required this.address});

  static const cardKey = ValueKey('dropoff-spot-card');
  static const instructionsKey = ValueKey('dropoff-spot-instructions');

  final DropoffSpot spot;
  final String address;

  @override
  Widget build(BuildContext context) {
    if (!spot.hasAny) return const SizedBox.shrink();
    final p = RideCardPalette(context);
    final addr = address.trim();
    final name = spot.venueName;
    // The venue's name is the title here, so the row names the curb only.
    final row = spot.spotLine == null
        ? null
        : _curbRow(spot, p.textPrimary, compact: false);
    final howTo = spot.spotInstructions;
    final ink = p.dark ? RidenColors.destinationFlagLight : dropoffInkLight;
    return RideCard(
      key: cardKey,
      padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'DROP-OFF DETAILS',
            style: GoogleFonts.poppins(
              color: p.textSecondary,
              fontSize: 10.sp,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (name != null) ...[
            SizedBox(height: 6.h),
            Text(
              name,
              key: const ValueKey('dropoff-venue-name'),
              style: GoogleFonts.poppins(
                color: p.textPrimary,
                fontSize: 15.sp,
                height: 1.3,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (addr.isNotEmpty && addr != name)
              Padding(
                padding: EdgeInsets.only(top: 2.h),
                child: Text(
                  addr,
                  style: GoogleFonts.poppins(
                    color: p.textSecondary,
                    fontSize: 12.5.sp,
                    height: 1.3,
                  ),
                ),
              ),
          ],
          if (row != null) ...[SizedBox(height: 8.h), row],
          if (howTo != null) ...[
            SizedBox(height: 10.h),
            Container(
              key: instructionsKey,
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 10.h),
              decoration: BoxDecoration(
                color: RidenColors.destinationFlagDeep.withValues(
                  alpha: p.dark ? 0.16 : 0.10,
                ),
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(
                  color: RidenColors.destinationFlagDeep.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.directions_car_filled_outlined,
                        size: 16,
                        color: ink,
                      ),
                      SizedBox(width: 6.w),
                      Flexible(
                        child: Text(
                          'Where to stop',
                          style: GoogleFonts.poppins(
                            color: ink,
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 4.h),
                  Text(
                    howTo,
                    style: GoogleFonts.poppins(
                      color: p.textPrimary,
                      fontSize: 13.5.sp,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
