import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/services/pickup_move_controller.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/pickup_hazard_box.dart';

/// The floating card over the pickup map while the driver's "meet here
/// instead" is out: "Waiting for rider…" with the time left, then — when
/// the rider keeps their pickup or does not answer — "Rider kept their
/// pickup" with the no-fault "Cancel — couldn't stop safely". Nothing in
/// any other phase.
class PickupMoveStatusCard extends StatefulWidget {
  const PickupMoveStatusCard({
    super.key,
    required this.state,
    required this.onUnsafeCancel,
    required this.onDismiss,
    this.clock = DateTime.now,
  });

  static const waitingKey = ValueKey('pickup-move-waiting');
  static const countdownKey = ValueKey('pickup-move-countdown');
  static const declinedKey = ValueKey('pickup-move-declined');
  static const unsafeCancelKey = ValueKey('pickup-move-unsafe-cancel');
  static const dismissKey = ValueKey('pickup-move-dismiss');

  static const unsafeCancelLabel = "Cancel — couldn't stop safely";

  final PickupMoveState state;
  final VoidCallback onUnsafeCancel;
  final VoidCallback onDismiss;
  final DateTime Function() clock;

  /// "1:05" for the time left (never negative).
  static String countdown(Duration left) {
    final s = left.isNegative ? 0 : (left.inMilliseconds / 1000).ceil();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  State<PickupMoveStatusCard> createState() => _PickupMoveStatusCardState();
}

class _PickupMoveStatusCardState extends State<PickupMoveStatusCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(PickupMoveStatusCard old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final waiting = widget.state.phase == PickupMovePhase.waiting;
    if (waiting && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!waiting) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    switch (s.phase) {
      case PickupMovePhase.waiting:
        return _waiting(context, s);
      case PickupMovePhase.declined:
        return _declined(context, s);
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _shell(
    BuildContext context, {
    required Key key,
    required Widget child,
  }) {
    final p = RideCardPalette(context);
    return Material(
      color: Colors.transparent,
      child: Container(
        key: key,
        padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 12.h),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(color: pickupWarningAmber.withValues(alpha: 0.6)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 16,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: child,
      ),
    );
  }

  TextStyle _title(RideCardPalette p) => GoogleFonts.poppins(
    color: p.textPrimary,
    fontSize: 14.5.sp,
    fontWeight: FontWeight.w700,
  );

  TextStyle _body(RideCardPalette p) =>
      GoogleFonts.poppins(color: p.textSecondary, fontSize: 12.5.sp);

  Widget _waiting(BuildContext context, PickupMoveState s) {
    final p = RideCardPalette(context);
    final until = s.expiresAt;
    final left = until == null
        ? Duration.zero
        : until.difference(widget.clock());
    final road = s.request?.road;
    return _shell(
      context,
      key: PickupMoveStatusCard.waitingKey,
      child: Row(
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: p.dark ? pickupWarningAmber : pickupWarningInkLight,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Waiting for rider…', style: _title(p)),
                SizedBox(height: 2.h),
                Text(
                  road == null
                      ? 'Asked to meet at a nearby spot'
                      : 'Asked to meet at $road',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _body(p),
                ),
              ],
            ),
          ),
          SizedBox(width: 8.w),
          Text(
            PickupMoveStatusCard.countdown(left),
            key: PickupMoveStatusCard.countdownKey,
            style: GoogleFonts.poppins(
              color: p.textPrimary,
              fontSize: 15.sp,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _declined(BuildContext context, PickupMoveState s) {
    final p = RideCardPalette(context);
    return _shell(
      context,
      key: PickupMoveStatusCard.declinedKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 20,
                color: p.dark ? pickupWarningAmber : pickupWarningInkLight,
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: Text('Rider kept their pickup', style: _title(p)),
              ),
              IconButton(
                key: PickupMoveStatusCard.dismissKey,
                tooltip: 'Close',
                visualDensity: VisualDensity.compact,
                onPressed: widget.onDismiss,
                icon: Icon(Icons.close_rounded, color: p.textSecondary),
              ),
            ],
          ),
          Text(
            s.expired
                ? "They didn't answer in time. If you can't stop there "
                      'safely, you can cancel without it counting against you.'
                : "If you can't stop there safely, you can cancel without it "
                      'counting against you.',
            style: _body(p),
          ),
          SizedBox(height: 10.h),
          RideOutlineButton(
            key: PickupMoveStatusCard.unsafeCancelKey,
            label: PickupMoveStatusCard.unsafeCancelLabel,
            icon: Icons.do_not_disturb_on_outlined,
            color: RideCardPalette.red,
            onTap: widget.onUnsafeCancel,
          ),
        ],
      ),
    );
  }
}
