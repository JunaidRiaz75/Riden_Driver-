import 'dart:async';

import 'package:flutter/material.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_haptics.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';

const Color _mute = Color(0xFFA9B0D6);

/// "m:ss" for a wait of [d].
String waitClock(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
}

/// First word of a passenger's name, or "your passenger".
String firstNameOf(String name) {
  final t = name.trim();
  return t.isEmpty ? 'your passenger' : t.split(RegExp(r'\s+')).first;
}

/// The queue id of the auto-arrive card for [rideId].
String autoArriveCardId(String rideId) => 'auto-arrive:$rideId';

/// The queue id of the "At destination?" card for [rideId].
String atDestinationCardId(String rideId) => 'at-destination:$rideId';

/// Screen 05: "You've arrived at pickup", shown after the app marked the
/// driver arrived by itself. A wait timer counts up from [arrivedAt]; "Tap if
/// location is wrong" hands back to the manual flow.
ArsbCard autoArriveCard({
  required String rideId,
  required String passengerName,
  required String pickupAddress,
  required DateTime arrivedAt,
  required VoidCallback onWrongLocation,
}) {
  return ArsbCard(
    id: autoArriveCardId(rideId),
    kind: ArsbCardKind.tripPrompt,
    eyebrow: 'ARSB · auto-arrive',
    placement: ArsbCardPlacement.aboveSheet,
    builder: (_) => AutoArriveCardBody(
      passengerName: passengerName,
      pickupAddress: pickupAddress,
      arrivedAt: arrivedAt,
      onWrongLocation: onWrongLocation,
    ),
  );
}

class AutoArriveCardBody extends StatefulWidget {
  const AutoArriveCardBody({
    super.key,
    required this.passengerName,
    required this.pickupAddress,
    required this.arrivedAt,
    required this.onWrongLocation,
    this.now,
  });

  final String passengerName;
  final String pickupAddress;
  final DateTime arrivedAt;
  final VoidCallback onWrongLocation;

  /// Test seam for the clock.
  final DateTime Function()? now;

  @override
  State<AutoArriveCardBody> createState() => _AutoArriveCardBodyState();
}

class _AutoArriveCardBodyState extends State<AutoArriveCardBody> {
  Timer? _tick;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final waited = _now().difference(widget.arrivedAt);
    final where = widget.pickupAddress.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "You've arrived at pickup",
                    style: AppTypography.h3(Colors.white),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Waiting for ${firstNameOf(widget.passengerName)}'
                    '${where.isEmpty ? '' : ' · $where'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall(_mute),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('Waiting', style: AppTypography.caption(_mute)),
                Text(
                  waitClock(waited),
                  key: const Key('auto-arrive-wait'),
                  style: ArsbSignature.mono(Colors.white, size: 26, height: 1.1),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        // A Wrap, not a Row: on a narrow phone or at a large text size the
        // link drops under the chip instead of overflowing.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 2,
          children: [
            const _NotifiedChip(),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onWrongLocation,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Tap if location is wrong',
                  key: const Key('auto-arrive-wrong'),
                  style: AppTypography.label(const Color(0xFF8FA3FF)).copyWith(
                    decoration: TextDecoration.underline,
                    decorationColor: const Color(0xFF8FA3FF),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _NotifiedChip extends StatelessWidget {
  const _NotifiedChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: ArsbSignature.go.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: ArsbSignature.go.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_rounded, size: 13, color: ArsbSignature.go),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Passenger notified',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.caption(ArsbSignature.go)
                  .copyWith(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// Screen 06: "At destination?" with a one-tap Complete. Nothing completes by
/// itself: the driver taps, and the tap runs the ordinary complete flow.
ArsbCard atDestinationCard({
  required String rideId,
  required String destinationAddress,
  required String? earnLabel,
  required Future<void> Function() onComplete,
  required VoidCallback onNotYet,
}) {
  return ArsbCard(
    id: atDestinationCardId(rideId),
    kind: ArsbCardKind.tripPrompt,
    eyebrow: 'ARSB · at destination',
    placement: ArsbCardPlacement.bottom,
    swipeDismissible: false,
    builder: (_) => AtDestinationCardBody(
      destinationAddress: destinationAddress,
      earnLabel: earnLabel,
      onComplete: onComplete,
      onNotYet: onNotYet,
    ),
  );
}

class AtDestinationCardBody extends StatefulWidget {
  const AtDestinationCardBody({
    super.key,
    required this.destinationAddress,
    required this.earnLabel,
    required this.onComplete,
    required this.onNotYet,
  });

  final String destinationAddress;

  /// "C$24.60", the driver's own estimate; null hides the row (never a guess).
  final String? earnLabel;
  final Future<void> Function() onComplete;
  final VoidCallback onNotYet;

  @override
  State<AtDestinationCardBody> createState() => _AtDestinationCardBodyState();
}

class _AtDestinationCardBodyState extends State<AtDestinationCardBody> {
  bool _busy = false;

  Future<void> _complete() async {
    if (_busy) return;
    setState(() => _busy = true);
    ArsbHaptics.confirm();
    try {
      await widget.onComplete();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final where = widget.destinationAddress.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'At destination?',
          style: AppTypography.h2(Colors.white)
              .copyWith(fontWeight: FontWeight.w600),
        ),
        if (where.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            where,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.bodySmall(_mute),
          ),
        ],
        if (widget.earnLabel != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(
              border: Border.symmetric(
                horizontal: BorderSide(color: Color(0x21FFFFFF)),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text("You'll earn", style: AppTypography.label(_mute)),
                Text(
                  widget.earnLabel!,
                  key: const Key('at-destination-earn'),
                  style: ArsbSignature.mono(RidenColors.moneyOrange, size: 22),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        Semantics(
          button: true,
          label: 'Complete trip',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _complete,
            child: Container(
              key: const Key('at-destination-complete'),
              height: 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ArsbSignature.go,
                borderRadius: BorderRadius.circular(25),
                boxShadow: [
                  BoxShadow(
                    color: ArsbSignature.go.withValues(alpha: 0.32),
                    blurRadius: 22,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF062414),
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.check_rounded,
                          size: 20,
                          color: Color(0xFF062414),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Complete trip',
                          style: AppTypography.button(const Color(0xFF062414)),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _busy ? null : widget.onNotYet,
          child: Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 2),
            child: Center(
              child: Text(
                'Not yet · keep driving',
                key: const Key('at-destination-not-yet'),
                style: AppTypography.label(_mute),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
