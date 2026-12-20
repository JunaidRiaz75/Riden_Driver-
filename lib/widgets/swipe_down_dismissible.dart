import 'package:flutter/material.dart';

/// Wraps sheet content (handle + its SingleChildScrollView) so a downward
/// swipe smoothly dismisses the whole sheet, from two different starting
/// points — the visible slide tracks the finger 1:1 in both cases, so
/// letting go early springs back and dragging further keeps following:
///
/// - Starting on the scrollable content, once it's already at the top:
///   handled internally via the [OverscrollNotification]s the scroll view
///   already emits at its boundary (BouncingScrollPhysics, the iOS default
///   already in use here, emits these natively) — this widget never adds
///   a competing recognizer over the scrollable area itself.
/// - Starting on the drag handle, which sits *outside* the scroll view (a
///   sibling, not a descendant): the handle's own GestureDetector forwards
///   its drag directly here via [handleExternalDragUpdate] /
///   [handleExternalDragEnd] — safe to add a recognizer there since it's a
///   non-overlapping region of the screen, never competing with the scroll
///   view's own gesture recognizer.
class SwipeDownDismissible extends StatefulWidget {
  final Widget child;
  final VoidCallback onDismiss;

  /// Only the drag handle dismisses: pulling the scrollable content down
  /// past its top just overscrolls, it never closes the sheet.
  final bool handleOnly;

  const SwipeDownDismissible({
    super.key,
    required this.child,
    required this.onDismiss,
    this.handleOnly = false,
  });

  @override
  State<SwipeDownDismissible> createState() => SwipeDownDismissibleState();
}

class SwipeDownDismissibleState extends State<SwipeDownDismissible>
    with SingleTickerProviderStateMixin {
  // Kept low so a short, deliberate pull is enough to commit — the driver
  // shouldn't have to drag most of the sheet's height for it to register.
  static const double _dismissThreshold = 70;
  static const double _flingVelocity = 400;
  static const double _maxDrag = 400;

  late final AnimationController _snap = AnimationController(
    vsync: this,
    // Short spring-back/dismiss-away duration so both the "let go early"
    // and "committed" cases resolve quickly instead of lingering.
    duration: const Duration(milliseconds: 140),
  );
  double _offset = 0;
  bool _dismissing = false;

  @override
  void dispose() {
    _snap.dispose();
    super.dispose();
  }

  void _applyDelta(double delta) {
    if (_dismissing) return;
    // 1:1 with the finger: any downward delta accumulates, any upward
    // delta (while already offset) lets go of it — no dead zone, no lag.
    setState(() => _offset = (_offset + delta).clamp(0.0, _maxDrag));
  }

  void _release(double velocity) {
    if (_dismissing || _offset <= 0) return;
    if (_offset > _dismissThreshold || velocity > _flingVelocity) {
      _dismissing = true;
      _animateTo(_maxDrag * 1.5, onDone: widget.onDismiss);
    } else {
      _animateTo(0);
    }
  }

  /// Called by the handle's own GestureDetector with the same primaryDelta
  /// a vertical drag reports — lets it drive the identical live-tracking
  /// slide/dismiss the content-area overscroll path already uses.
  void handleExternalDragUpdate(double primaryDelta) => _applyDelta(primaryDelta);

  void handleExternalDragEnd(double primaryVelocity) => _release(primaryVelocity);

  void _animateTo(double target, {VoidCallback? onDone}) {
    final animation = Tween<double>(begin: _offset, end: target).animate(
      CurvedAnimation(parent: _snap, curve: Curves.easeOut),
    );
    void tick() {
      if (!mounted) return;
      setState(() => _offset = animation.value);
    }

    animation.addListener(tick);
    _snap
      ..reset()
      ..forward().whenComplete(() {
        animation.removeListener(tick);
        onDone?.call();
      });
  }

  bool _onNotification(ScrollNotification notification) {
    if (_dismissing || widget.handleOnly) return false;
    if (notification is OverscrollNotification &&
        notification.metrics.axis == Axis.vertical &&
        notification.overscroll < 0) {
      // Dragging down while already at the top — overscroll is negative
      // here, so negating it accumulates a positive slide-down offset.
      _applyDelta(-notification.overscroll);
    } else if (notification is ScrollEndNotification && _offset > 0) {
      _release(notification.dragDetails?.primaryVelocity ?? 0);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onNotification,
      child: Transform.translate(
        offset: Offset(0, _offset),
        child: widget.child,
      ),
    );
  }
}
