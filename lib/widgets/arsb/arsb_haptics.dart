import 'package:flutter/services.dart';

/// Haptic feedback for the ARSB layer, in three weights. Every call is
/// best-effort: a platform without haptics (or a test) just does nothing.
class ArsbHaptics {
  const ArsbHaptics._();

  /// Master switch (a test can turn it off to keep the log quiet).
  static bool enabled = true;

  /// A choice was made (a segment, a digit box, a tab).
  static void selection() => _run(HapticFeedback.selectionClick);

  /// Something was confirmed.
  static void confirm() => _run(HapticFeedback.mediumImpact);

  /// A high-stakes action (decline, escalate, "I need help").
  static void heavy() => _run(HapticFeedback.heavyImpact);

  /// A single light tap.
  static void light() => _run(HapticFeedback.lightImpact);

  /// Two light taps ~90 ms apart: the Thrust alert's signature.
  static void doubleLight() {
    _run(HapticFeedback.lightImpact);
    if (!enabled) return;
    Future<void>.delayed(const Duration(milliseconds: 90), () => _run(HapticFeedback.lightImpact));
  }

  static void _run(Future<void> Function() call) {
    if (!enabled) return;
    try {
      call();
    } catch (_) {}
  }
}
