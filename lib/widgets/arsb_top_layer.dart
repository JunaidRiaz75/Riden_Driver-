import 'dart:async';

import 'package:flutter/material.dart';
import 'package:riden_driver_app/services/sos_alert_overlay.dart';
import 'package:riden_driver_app/utils/overlay_access.dart';

/// One banner on the [ArsbTopLayer].
class _TopSlot {
  _TopSlot({
    required this.key,
    required this.priority,
    required this.builder,
    required this.duration,
  }) : seq = _next++;

  static int _next = 0;

  final String key;

  /// Arrival order, to keep equal-priority banners in the order they came.
  final int seq;

  /// Lower is nearer the top: a geofence alert sits above a coaching tip.
  final int priority;
  final WidgetBuilder builder;
  final Duration duration;
  Timer? timer;
}

/// A strip pinned under the status bar, above every screen, for the ARSB's
/// transient banners (geofence alert, coaching tip, nudge, "report ready").
///
///  * Banners **stack** instead of overlapping, ordered by priority.
///  * One banner per key: showing the same key again **replaces** it and
///    restarts its timer ("a newer alert arrives").
///  * Each banner **auto-dismisses** after its duration.
///  * The strip is not full-screen: only a banner's own rectangle can take a
///    touch, and a banner wrapped in [IgnorePointer] lets even that fall
///    through to the map beneath.
///
/// Like [SosAlertOverlay], it is an app-level [OverlayEntry], so it survives
/// screen and sheet changes.
class ArsbTopLayer {
  ArsbTopLayer._();

  static final ValueNotifier<List<_TopSlot>> _slots = ValueNotifier<List<_TopSlot>>(const []);
  static OverlayEntry? _entry;

  /// How far down the strip starts when the passenger-SOS banner (also pinned
  /// to the top) is up.
  static const double _sosClearance = 150;

  static bool isShowing(String key) => _slots.value.any((s) => s.key == key);

  /// Total banners currently up (tests, diagnostics).
  static int get count => _slots.value.length;

  /// Shows [builder] under [key], replacing any banner already using it.
  static void show({
    required String key,
    required WidgetBuilder builder,
    Duration duration = const Duration(seconds: 6),
    int priority = 5,
  }) {
    final overlay = rootOverlayState();
    if (overlay == null) {
      // No navigator yet (cold start): try again once the first frame is up.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (rootOverlayState() != null) {
          show(key: key, builder: builder, duration: duration, priority: priority);
        }
      });
      return;
    }

    final slot = _TopSlot(key: key, priority: priority, builder: builder, duration: duration);
    slot.timer = Timer(duration, () => hide(key));

    // Replacing a banner must stop the old one's timer.
    for (final old in _slots.value) {
      if (old.key == key) old.timer?.cancel();
    }
    final next = _slots.value.where((s) => s.key != key).toList()
      ..add(slot)
      ..sort((a, b) {
        final byPriority = a.priority.compareTo(b.priority);
        return byPriority != 0 ? byPriority : a.seq.compareTo(b.seq);
      });
    _slots.value = next;

    if (_entry == null) {
      _entry = OverlayEntry(builder: (_) => const _TopLayerView());
      overlay.insert(_entry!);
    }
  }

  static void hide(String key) {
    final remaining = <_TopSlot>[];
    for (final s in _slots.value) {
      if (s.key == key) {
        s.timer?.cancel();
      } else {
        remaining.add(s);
      }
    }
    _slots.value = remaining;
    if (remaining.isEmpty) _removeEntry();
  }

  /// Removes every banner at once (the ride ended).
  static void hideAll() {
    for (final s in _slots.value) {
      s.timer?.cancel();
    }
    _slots.value = const [];
    _removeEntry();
  }

  static void _removeEntry() {
    _entry?.remove();
    _entry = null;
  }
}

class _TopLayerView extends StatelessWidget {
  const _TopLayerView();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          bottom: false,
          child: ValueListenableBuilder<List<_TopSlot>>(
            valueListenable: ArsbTopLayer._slots,
            builder: (context, slots, _) {
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  12,
                  SosAlertOverlay.isShowing ? ArsbTopLayer._sosClearance : 8,
                  12,
                  0,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final slot in slots)
                      Padding(
                        key: ValueKey<String>(slot.key),
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _SlideIn(child: Builder(builder: slot.builder)),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Fades and drops a banner in; no exit animation (it is removed outright).
class _SlideIn extends StatelessWidget {
  const _SlideIn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, -18 * (1 - t)), child: child),
      ),
      child: child,
    );
  }
}
