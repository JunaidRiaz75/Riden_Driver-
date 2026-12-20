import 'package:flutter/material.dart';

/// Shared drag/extent state machine for the ride-flow bottom sheets
/// (PickupDetailsSheet, ActiveRideSheet). Both had this exact logic
/// duplicated — same fields, same free-follow-then-snap drag math, same
/// velocity thresholds — copy-pasted between the two files. Extracted here
/// so it only has to be tuned once, and so both sheets can widen the area
/// that responds to a direct drag beyond just the thin handle bar (see
/// [dragArea] below), which is the actual "more sensitive to up/down
/// gestures" fix: previously only the ~4px handle got this 1:1 finger
/// tracking — everywhere else on the sheet fell back to
/// DraggableScrollableSheet's own indirect drag-via-scroll-overscroll,
/// which is noticeably less immediate, especially on the collapsed bar
/// (whose content is a single Row with nothing to actually scroll).
class RideSheetDragController {
  RideSheetDragController({
    required this.collapsedSize,
    required this.expandedSize,
    this.detailsVisibleThreshold = 0.4,
  });

  /// Not final: a sheet whose collapsed content grows (an extra action row)
  /// raises it so that content isn't clipped.
  double collapsedSize;
  final double expandedSize;

  /// Above this extent, a sheet shows its full "expanded" content; at or
  /// below it, the compact collapsed summary shows instead.
  final double detailsVisibleThreshold;

  final DraggableScrollableController sheetController =
      DraggableScrollableController();

  /// Locally-tracked running value, seeded once at drag start and updated
  /// purely by accumulating deltas — NOT by re-reading sheetController.size
  /// on every update. That getter can lag a frame behind the jumpTo() that
  /// was just issued, so re-reading it mid-gesture made the sheet feel
  /// stuck/unresponsive, especially expanding up from a small collapsed
  /// state.
  double? _dragExtent;

  void dispose() => sheetController.dispose();

  /// Tap the handle: snap to whichever end is currently NOT showing.
  void toggle(double currentExtent) {
    final target = currentExtent > detailsVisibleThreshold
        ? collapsedSize
        : expandedSize;
    sheetController.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void onDragStart(DragStartDetails details, double currentExtent) {
    _dragExtent = sheetController.isAttached
        ? sheetController.size
        : currentExtent;
  }

  void onDragUpdate(DragUpdateDetails details, double screenHeight) {
    if (_dragExtent == null || !sheetController.isAttached) return;
    _dragExtent = (_dragExtent! - details.primaryDelta! / screenHeight).clamp(
      collapsedSize,
      expandedSize,
    );
    sheetController.jumpTo(_dragExtent!);
  }

  void onDragEnd(DragEndDetails details) {
    if (!sheetController.isAttached) return;
    final velocity = details.primaryVelocity ?? 0;
    final current = _dragExtent ?? sheetController.size;
    double target;
    if (velocity < -300) {
      target = expandedSize;
    } else if (velocity > 300) {
      target = collapsedSize;
    } else {
      final mid = (collapsedSize + expandedSize) / 2;
      target = current > mid ? expandedSize : collapsedSize;
    }
    _dragExtent = null;
    sheetController.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  /// Wraps [child] so a tap toggles collapsed/expanded and a vertical drag
  /// free-follows the finger then snaps to whichever end is closer — the
  /// same handling the handle bar already had. Wrap the handle itself with
  /// this, and — this is the responsiveness fix — also wrap the collapsed
  /// summary content with it, so the driver isn't restricted to grabbing a
  /// 4px-tall bar to resize the sheet.
  Widget dragArea({
    required Widget child,
    required double currentExtent,
    required BuildContext context,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => toggle(currentExtent),
      onVerticalDragStart: (d) => onDragStart(d, currentExtent),
      onVerticalDragUpdate: (d) =>
          onDragUpdate(d, MediaQuery.of(context).size.height),
      onVerticalDragEnd: onDragEnd,
      child: child,
    );
  }
}
