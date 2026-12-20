import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/models/ride_swap.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/arsb/countdown_ring.dart';
import 'package:riden_driver_app/widgets/main_action_button.dart';
import 'package:riden_driver_app/widgets/request_card.dart';

// Wrong-car swap, driver side (design preview "ride-swap-preview", screens 3
// and 4): the "This rider booked another car" dialog, the "Pick up Sam
// instead?" offer card and the "Your rider got into another Riden car"
// banner. Drivers never see a fare or a PIN here.

String _name(String s, String fallback) => s.isEmpty ? fallback : s;

/// The queue id of the swap offer card for [rideId].
String swapOfferCardId(String rideId) => 'swap-offer:$rideId';

/// Screen 3. Pops `true` for "Take {name}'s trip" and `false` for "Back".
class SwapAvailableDialog extends StatelessWidget {
  const SwapAvailableDialog({
    super.key,
    required this.swap,
    required this.currentRiderFirstName,
  });

  final SwapCandidate swap;

  /// First name of the rider on the ride the driver was assigned (the one
  /// who will be offered to another driver or matched again).
  final String currentRiderFirstName;

  static const String title = 'This rider booked another car';

  String get _rider => _name(swap.riderFirstName, 'this rider');

  String get takeLabel => swap.riderFirstName.isEmpty
      ? 'Take this trip'
      : 'Take ${swap.riderFirstName}\'s trip';

  @override
  Widget build(BuildContext context) {
    final mute = Theme.of(context).textTheme.bodySmall?.color;
    return AlertDialog(
      title: const Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'The PIN belongs to $_rider\'s trip, booked with a driver right '
              'nearby. You can take that trip instead.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            _kv('Rider', _name(swap.riderFirstName, '')),
            _kv('Drop-off', swap.dropoffShort),
            _kv('Ride type', swap.rideType),
            const SizedBox(height: 4),
            _note(context, mute),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('swap-back'),
          onPressed: () => Get.back(result: false),
          child: const Text('Back'),
        ),
        ElevatedButton(
          key: const ValueKey('swap-take'),
          onPressed: () => Get.back(result: true),
          child: Text(takeLabel),
        ),
      ],
    );
  }

  Widget _kv(String k, String v) {
    if (v.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 74,
            child: Text(k, style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ),
          Expanded(
            child: Text(
              v,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _note(BuildContext context, Color? mute) {
    final current = _name(currentRiderFirstName, 'Your current rider');
    final original = swap.riderFirstName.isEmpty
        ? 'the other rider\'s original driver'
        : '${swap.riderFirstName}\'s original driver';
    return Container(
      key: const ValueKey('swap-note'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$current will be offered to $original, or matched again with the '
        'price kept.',
        style: TextStyle(fontSize: 11.5, height: 1.35, color: mute),
      ),
    );
  }
}

/// Screen 4's "Pick up Sam instead?" card: the ride request card's glass
/// frame, progress strip and Pickup / Destination blocks, a countdown ring,
/// and Decline / Accept (the app's own Accept button).
class SwapOfferCard extends StatefulWidget {
  const SwapOfferCard({
    super.key,
    required this.offer,
    required this.onAccept,
    required this.onDecline,
    required this.onExpired,
    this.isAccepting = false,
    this.now,
  });

  final SwapOffer offer;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  /// The countdown reached zero.
  final VoidCallback onExpired;

  /// Accept is awaiting the server: both buttons are disabled.
  final bool isAccepting;

  /// Test seam for the clock.
  final DateTime Function()? now;

  /// "Same spot · 40 m away" (the pickup is where the driver already is).
  static String subtitleFor(int metres) => 'Same spot · $metres m away';

  static String titleFor(String firstName) => firstName.isEmpty
      ? 'Pick up another rider instead?'
      : 'Pick up $firstName instead?';

  @override
  State<SwapOfferCard> createState() => _SwapOfferCardState();
}

class _SwapOfferCardState extends State<SwapOfferCard> {
  Timer? _tick;
  late final Duration _total;
  bool _expiredFired = false;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    final left = widget.offer.remainingAt(_now());
    _total = left.inSeconds < 1 ? const Duration(seconds: 1) : left;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _onTick() {
    if (!mounted) return;
    if (widget.offer.remainingAt(_now()) <= Duration.zero && !_expiredFired) {
      _expiredFired = true;
      _tick?.cancel();
      widget.onExpired();
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : AppColors.textDark;
    final left = widget.offer.remainingAt(_now());
    final secs = (left.inMilliseconds / 1000).ceil();
    return Container(
      key: const ValueKey('swap-offer-card'),
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(40.r),
        border: Border.all(
          color: const Color(0xFF5B7CFA).withValues(alpha: 0.3),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF5B7CFA).withValues(alpha: 0.2),
            blurRadius: 15.r,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(40.r),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
          child: Container(
            color: dark
                ? const Color(0xFF100D30).withValues(alpha: 0.85)
                : Colors.white.withValues(alpha: 0.9),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RequestCard.progressBar(
                  _total.inMilliseconds == 0
                      ? 0
                      : left.inMilliseconds / _total.inMilliseconds,
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(15.w, 15.h, 15.w, 15.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _header(ink, secs),
                      SizedBox(height: 12.h),
                      _details(dark),
                      SizedBox(height: 14.h),
                      _buttons(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(Color ink, int secs) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                SwapOfferCard.titleFor(widget.offer.riderFirstName),
                key: const ValueKey('swap-offer-title'),
                style: AppTypography.bodyLarge(ink).copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (widget.offer.pickupDistanceM case final int m)
                Text(
                  SwapOfferCard.subtitleFor(m),
                  key: const ValueKey('swap-offer-subtitle'),
                  style: AppTypography.bodySmall(const Color(0xFF9AA1AD)),
                ),
            ],
          ),
        ),
        SizedBox(width: 10.w),
        CountdownRing(
          key: const ValueKey('swap-offer-ring'),
          secondsRemaining: secs,
          totalSeconds: _total.inSeconds < 1 ? 1 : _total.inSeconds,
          size: 44,
          strokeWidth: 4,
          color: const Color(0xFF26A766),
        ),
      ],
    );
  }

  Widget _details(bool dark) {
    final o = widget.offer;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (o.pickupShort.isNotEmpty)
                RequestCard.infoSection(
                  isDarkMode: dark,
                  header: 'Pickup',
                  address: o.pickupShort,
                ),
              if (o.pickupShort.isNotEmpty && o.dropoffShort.isNotEmpty)
                SizedBox(height: 12.h),
              if (o.dropoffShort.isNotEmpty)
                RequestCard.infoSection(
                  isDarkMode: dark,
                  header: 'Destination',
                  address: o.dropoffShort,
                ),
            ],
          ),
        ),
        if (o.rideType.isNotEmpty) ...[
          SizedBox(width: 10.w),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.topRight,
              child: _ridePill(dark, o.rideType),
            ),
          ),
        ],
      ],
    );
  }

  /// The request card's car pill, without a picture (the frame carries none).
  Widget _ridePill(bool dark, String label) {
    final ink = dark ? Colors.white : AppColors.textDark;
    return Container(
      key: const ValueKey('swap-offer-ride-type'),
      padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.directions_car_filled_outlined, color: ink, size: 15.sp),
          SizedBox(width: 6.w),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                color: ink,
                fontSize: 10.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buttons() {
    final busy = widget.isAccepting;
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            key: const ValueKey('swap-decline'),
            onTap: busy ? null : widget.onDecline,
            child: Opacity(
              opacity: busy ? 0.45 : 1,
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: RidenColors.containerGray,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: RidenColors.divider),
                ),
                child: Text(
                  'Decline',
                  style: AppTypography.button(RidenColors.textPrimary),
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: 10.w),
        Expanded(
          child: MainActionButton(
            key: const ValueKey('swap-accept'),
            text: 'Accept',
            isRequesting: true,
            isLoading: busy,
            onTap: widget.onAccept,
          ),
        ),
      ],
    );
  }
}

/// The swap offer as a queue entry (P1_CARD_QUEUE on): the queue decides when
/// it may show, the card wears the ride request card's look.
ArsbCard swapOfferQueueCard({
  required SwapOffer offer,
  required VoidCallback onAccept,
  required VoidCallback onDecline,
  required VoidCallback onExpired,
  RxBool? accepting,
}) {
  Widget card(bool busy) => SwapOfferCard(
    offer: offer,
    isAccepting: busy,
    onAccept: onAccept,
    onDecline: onDecline,
    onExpired: onExpired,
  );
  return ArsbCard(
    id: swapOfferCardId(offer.rideId),
    kind: ArsbCardKind.swapOffer,
    expiresAt: offer.expiresAt,
    frameless: true,
    swipeDismissible: false,
    builder: (_) =>
        accepting == null ? card(false) : Obx(() => card(accepting.value)),
  );
}

/// Screen 4's top banner: "Your rider got into another Riden car".
class SwapAwayBanner extends StatelessWidget {
  const SwapAwayBanner({super.key, required this.notice});

  final SwapAwayNotice notice;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: Container(
        key: const ValueKey('swap-away-banner'),
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF1E1A4D) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: const Border(
            left: BorderSide(color: Color(0xFF26A766), width: 4),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              SwapAwayNotice.title,
              style: AppTypography.label(
                dark ? Colors.white : AppColors.textDark,
              ).copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              notice.body,
              style: AppTypography.bodySmall(
                dark ? const Color(0xFFA9B0D6) : AppColors.textLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
