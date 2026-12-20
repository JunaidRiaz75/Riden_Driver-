import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/models/pickup_spot.dart';
import 'package:riden_driver_app/models/pickup_stop_check.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/pickup_hazard_box.dart';

/// The rider's precise pickup on the driver's screens: the "Back lane" or
/// "Pickup spot" chip, the venue spot / road, the rider's note and who the
/// ride was booked for. Every piece
/// draws only when the server sent it, so with an older server nothing here
/// shows and the screens look as before.

/// Small amber "Back lane" chip: the car goes round the back, not to the
/// front street, so it stands apart from the grey info chips.
class BackLaneChip extends StatelessWidget {
  const BackLaneChip({super.key, this.compact = false});

  static const chipKey = ValueKey('pickup-back-lane-chip');

  /// Smaller type for the offer card and the collapsed sheet row.
  final bool compact;

  @override
  Widget build(BuildContext context) => SpotChip(
    key: chipKey,
    label: 'Back lane',
    semantics: 'Pickup in the back lane',
    icon: Icons.signpost_outlined,
    accent: RideCardPalette.amber,
    // Amber ink is too light on white; a deep amber reads in light mode.
    lightInk: const Color(0xFF8A5A00),
    compact: compact,
  );
}

/// Teal "Pickup spot" chip: the rider waits at a named spot at an airport
/// or another busy venue. Teal is the app's pickup / passenger colour, so it
/// reads apart from the amber back-lane chip.
class PickupSpotChip extends StatelessWidget {
  const PickupSpotChip({super.key, this.compact = false});

  static const chipKey = ValueKey('pickup-spot-chip');

  /// Smaller type for the offer card and the collapsed sheet row.
  final bool compact;

  @override
  Widget build(BuildContext context) => SpotChip(
    key: chipKey,
    label: 'Pickup spot',
    semantics: 'Pickup at a named pickup spot',
    icon: Icons.pin_drop_outlined,
    accent: RidenColors.passengerTeal,
    lightInk: spotInkLight,
    compact: compact,
  );
}

/// Teal is too light for text on white; this deep teal reads in light mode.
const spotInkLight = Color(0xFF0B7A8C);

/// The shared tinted chip of the pickup and drop-off details ("Back lane",
/// "Pickup spot", "Drop-off curb"), so they read as one system.
class SpotChip extends StatelessWidget {
  const SpotChip({
    super.key,
    required this.label,
    required this.semantics,
    required this.icon,
    required this.accent,
    required this.lightInk,
    required this.compact,
  });

  final String label;
  final String semantics;
  final IconData icon;
  final Color accent;
  final Color lightInk;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? accent : lightInk;
    return Semantics(
      label: semantics,
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7.w : 8.w,
          vertical: compact ? 2.h : 4.h,
        ),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(compact ? 10.r : 8.r),
          border: Border.all(color: accent.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 12 : 14, color: ink),
            SizedBox(width: 4.w),
            Text(
              label,
              maxLines: 1,
              style: GoogleFonts.poppins(
                color: ink,
                fontSize: compact ? 10.5.sp : 11.5.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Back lane" / "Pickup spot" chip, the spot's name and level, and/or the
/// road in subdued text; nothing when none of them.
Widget? _sideRow(
  PickupSpot spot,
  Color subdued, {
  required bool compact,
  Color? spotColor,
}) {
  final road = spot.roadLine;
  final spotLine = spot.isSpot ? spot.spotLine : null;
  if (!spot.isBackLane && !spot.isSpot && road == null) return null;
  return Wrap(
    spacing: 6.w,
    runSpacing: 4.h,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      if (spot.isSpot) PickupSpotChip(compact: compact),
      if (spot.isBackLane) BackLaneChip(compact: compact),
      if (spotLine != null)
        Text(
          spotLine,
          key: const ValueKey('pickup-spot-line'),
          maxLines: compact ? 2 : null,
          overflow: compact ? TextOverflow.ellipsis : null,
          style: compact
              ? AppTypography.bodySmall(
                  spotColor ?? subdued,
                ).copyWith(fontWeight: FontWeight.w600)
              : GoogleFonts.poppins(
                  color: spotColor ?? subdued,
                  fontSize: 13.5.sp,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                ),
        ),
      if (road != null)
        Text(
          road,
          key: const ValueKey('pickup-road'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.bodySmall(subdued),
        ),
    ],
  );
}

/// Offer card: under the pickup title, the full address (when the title is
/// the venue / rider's place name), the back-lane or pickup-spot chip with
/// the spot's name and level / road, and the rider's note on at most two
/// lines.
class OfferPickupSpotLines extends StatelessWidget {
  const OfferPickupSpotLines({
    super.key,
    required this.spot,
    required this.address,
    required this.isDarkMode,
  });

  static const noteKey = ValueKey('offer-pickup-note');

  final PickupSpot spot;
  final String address;
  final bool isDarkMode;

  @override
  Widget build(BuildContext context) {
    final subdued = isDarkMode
        ? Colors.white70
        : AppColors.textDark.withValues(alpha: 0.7);
    final addr = address.trim();
    final title = spot.title;
    final showAddress = title != null && addr.isNotEmpty && addr != title;
    final side = _sideRow(
      spot,
      subdued,
      compact: true,
      spotColor: isDarkMode ? Colors.white : AppColors.textDark,
    );
    final note = spot.note;
    return Column(
      key: const ValueKey('offer-pickup-spot'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A venue spot is the subline right under the venue title.
        if (spot.isSpot && side != null) ...[SizedBox(height: 4.h), side],
        if (showAddress) ...[
          SizedBox(height: spot.isSpot ? 4.h : 2.h),
          Text(
            addr,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.bodySmall(subdued),
          ),
        ],
        if (!spot.isSpot && side != null) ...[SizedBox(height: 5.h), side],
        if (note != null) ...[
          SizedBox(height: 5.h),
          Row(
            key: noteKey,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: const Icon(
                  Icons.sticky_note_2_outlined,
                  size: 14,
                  color: Color(0xFF8FA3FF),
                ),
              ),
              SizedBox(width: 5.w),
              Expanded(
                child: Text(
                  note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall(
                    isDarkMode ? Colors.white : AppColors.textDark,
                  ).copyWith(fontStyle: FontStyle.italic),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Pickup sheet (heading to / waiting at the pickup): the venue / place
/// name, the back-lane or pickup-spot chip with the spot's name and level /
/// road, the spot's instructions and the rider's whole note in highlighted
/// boxes, and who the ride was booked for. When the server's stop check
/// found a problem with the pin, an amber "Pickup may be hard to stop at"
/// box (with the safer spot it found). Draws nothing when the ride has
/// none of it.
class PickupSpotCard extends StatelessWidget {
  const PickupSpotCard({
    super.key,
    required this.spot,
    required this.address,
    this.stopCheck = PickupStopCheck.none,
  });

  static const cardKey = ValueKey('pickup-spot-card');
  static const noteKey = ValueKey('pickup-rider-note');
  static const driverNoteKey = ValueKey('pickup-driver-note');
  static const spotInstructionsKey = ValueKey('pickup-spot-instructions');

  final PickupSpot spot;
  final String address;
  final PickupStopCheck stopCheck;

  @override
  Widget build(BuildContext context) {
    if (!spot.hasAny && !stopCheck.hasWarning) return const SizedBox.shrink();
    final p = RideCardPalette(context);
    final addr = address.trim();
    final name = spot.title;
    final side = _sideRow(
      spot,
      p.textSecondary,
      compact: false,
      spotColor: p.textPrimary,
    );
    final howTo = spot.spotInstructions;
    final note = spot.note;
    final booker = spot.driverNote;
    final children = <Widget>[
      Text(
        'PICKUP DETAILS',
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
          key: const ValueKey('pickup-place-name'),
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
      if (side != null) ...[SizedBox(height: 8.h), side],
      if (stopCheck.hasWarning) ...[
        SizedBox(height: 10.h),
        PickupHazardBox(check: stopCheck),
      ],
      if (howTo != null) ...[
        SizedBox(height: 10.h),
        _noteBox(
          p,
          key: spotInstructionsKey,
          accent: RidenColors.passengerTeal,
          headingInk: p.dark ? RidenColors.passengerTeal : spotInkLight,
          icon: Icons.directions_walk_rounded,
          heading: 'How to find your rider',
          body: howTo,
        ),
      ],
      if (note != null) ...[
        SizedBox(height: 10.h),
        _noteBox(
          p,
          key: noteKey,
          accent: RideCardPalette.blueSoft,
          headingInk: RideCardPalette.blueSoft,
          icon: Icons.sticky_note_2_outlined,
          heading: "Rider's note",
          body: note,
        ),
      ],
      if (booker != null) ...[
        SizedBox(height: 10.h),
        Row(
          key: driverNoteKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.person_outline_rounded,
              size: 16,
              color: p.textSecondary,
            ),
            SizedBox(width: 6.w),
            Expanded(
              child: Text(
                booker,
                style: GoogleFonts.poppins(
                  color: p.textPrimary,
                  fontSize: 12.5.sp,
                  height: 1.3,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ],
    ];
    return RideCard(
      key: cardKey,
      padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  /// Whole text (the spot's instructions or the rider's own words) in a
  /// tinted box the eye lands on.
  Widget _noteBox(
    RideCardPalette p, {
    required Key key,
    required Color accent,
    required Color headingInk,
    required IconData icon,
    required String heading,
    required String body,
  }) {
    return Container(
      key: key,
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 10.h),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: p.dark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: accent.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: headingInk),
              SizedBox(width: 6.w),
              Flexible(
                child: Text(
                  heading,
                  style: GoogleFonts.poppins(
                    color: headingInk,
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 4.h),
          Text(
            body,
            style: GoogleFonts.poppins(
              color: p.textPrimary,
              fontSize: 13.5.sp,
              height: 1.35,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
