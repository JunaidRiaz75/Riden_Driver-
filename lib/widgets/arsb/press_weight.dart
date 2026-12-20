import 'package:flutter/material.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_haptics.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';

/// The "weight" of a high-stakes button: while a finger is down it shrinks to
/// 98 % and its colour deepens, and a heavy haptic marks the press.
///
/// It watches raw pointers, so it never competes with the child's own tap
/// handling and never changes layout (a transform only).
class PressWeight extends StatefulWidget {
  const PressWeight({
    super.key,
    required this.child,
    this.enabled = true,
    this.borderRadius = BorderRadius.zero,
    this.haptic = true,
  });

  final Widget child;
  final bool enabled;
  final BorderRadius borderRadius;
  final bool haptic;

  @override
  State<PressWeight> createState() => _PressWeightState();
}

class _PressWeightState extends State<PressWeight> {
  bool _down = false;

  void _set(bool down) {
    if (_down == down || !mounted) return;
    setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final active = _down && widget.enabled;
    final reduced = ArsbMotion.reduced(context);
    final duration = reduced ? Duration.zero : ArsbMotion.press;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (!widget.enabled) return;
        _set(true);
        if (widget.haptic) ArsbHaptics.heavy();
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: active && !reduced ? 0.98 : 1,
        duration: duration,
        curve: Curves.easeOut,
        child: Stack(
          children: [
            widget.child,
            // Deepen: a dark veil that does not catch touches.
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: duration,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: active ? 0.16 : 0),
                    borderRadius: widget.borderRadius,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
