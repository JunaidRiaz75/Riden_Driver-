import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// The pill-shaped grab bar shown at the top of every hand-rolled sheet.
///
/// When [onDismiss] is given, the bar is itself the drag target: a downward
/// swipe, or a left/right swipe, (past a small distance, or a quick fling)
/// calls it — the same close callback the sheet's back/menu button already
/// uses. Padding around the bar enlarges the touch target so it's easy to
/// grab without needing to hit the thin 4px line exactly.
///
/// When [onDismiss] is omitted, this renders as a static bright bar with no
/// gesture — used on ride-critical sheets (active ride, pickup details, home
/// options mid-trip) where an accidental swipe shouldn't be able to knock
/// the driver out of ride-tracking UI.
class RidenDragHandle extends StatefulWidget {
  const RidenDragHandle({
    super.key,
    this.onDismiss,
    this.onDragUpdate,
    this.onDragEnd,
  });

  final VoidCallback? onDismiss;
  final ValueChanged<DragUpdateDetails>? onDragUpdate;
  final ValueChanged<DragEndDetails>? onDragEnd;

  @override
  State<RidenDragHandle> createState() => _RidenDragHandleState();
}

class _RidenDragHandleState extends State<RidenDragHandle> {
  double _dragDistance = 0;
  double _dragDistanceX = 0;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bar = Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(vertical: 12.h),
      color: Colors.transparent,
      child: Center(
        child: Container(
          width: 48,
          height: 4,
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFFDBCECE) : Colors.black,
            borderRadius: BorderRadius.circular(2.r),
          ),
        ),
      ),
    );

    final onDismiss = widget.onDismiss;
    if (onDismiss == null) return bar;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (details) {
        final onDragUpdate = widget.onDragUpdate;
        if (onDragUpdate != null) {
          onDragUpdate(details);
          return;
        }
        if (details.primaryDelta! > 0) _dragDistance += details.primaryDelta!;
      },
      onVerticalDragEnd: (details) {
        final onDragEnd = widget.onDragEnd;
        if (onDragEnd != null) {
          onDragEnd(details);
          _dragDistance = 0;
          return;
        }
        final flingDown = (details.primaryVelocity ?? 0) > 300;
        if (flingDown || _dragDistance > 40) onDismiss();
        _dragDistance = 0;
      },
      // Left or right — same gated thresholds as the vertical swipe, so a
      // small/slow drag (e.g. an imprecise tap) can't accidentally dismiss.
      onHorizontalDragUpdate: (details) {
        _dragDistanceX += details.primaryDelta!.abs();
      },
      onHorizontalDragEnd: (details) {
        final fling = (details.primaryVelocity ?? 0).abs() > 300;
        if (fling || _dragDistanceX > 40) onDismiss();
        _dragDistanceX = 0;
      },
      child: bar,
    );
  }
}
