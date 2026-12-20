import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// Visual-only free-wait countdown, 2:00 -> 0:00, then switches to an
/// elapsed "waiting charges accruing" indicator. No fare math here — the
/// backend computes the actual waiting-charge amount at ride-complete.
class WaitingChargeIndicator extends StatelessWidget {
  final DateTime arrivedAt;
  static const Duration freeWaitDuration = Duration(minutes: 2);

  const WaitingChargeIndicator({super.key, required this.arrivedAt});

  static bool isFreeWait(DateTime arrivedAt) =>
      DateTime.now().difference(arrivedAt) < freeWaitDuration;

  /// "Free wait: 01:32" / "Waiting charges accruing · 00:14" — shared so
  /// callers with their own tight layout (no room for the full widget
  /// below) can show the same text inline instead.
  static String textFor(DateTime arrivedAt) {
    final elapsed = DateTime.now().difference(arrivedAt);
    final remaining = freeWaitDuration - elapsed;
    final isFree = remaining > Duration.zero;
    final shown = isFree ? remaining : (elapsed - freeWaitDuration);
    final mm = shown.inMinutes.remainder(60).toString().padLeft(2, '0');
    final ss = shown.inSeconds.remainder(60).toString().padLeft(2, '0');
    return isFree
        ? 'Free wait: $mm:$ss'
        : 'Waiting charges accruing · $mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final isFree = isFreeWait(arrivedAt);
    final color = isFree ? RidenColors.successGreen : RidenColors.warningGold;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8.r),
      ),
      child: Text(textFor(arrivedAt), style: AppTypography.bodySmall(color)),
    );
  }
}
