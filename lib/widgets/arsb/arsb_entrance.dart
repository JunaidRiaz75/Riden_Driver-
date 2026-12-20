import 'package:flutter/material.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';

/// The standard ARSB entrance: the child fades in while sliding [offset] dp
/// toward its resting place (12 dp up by default), 250 ms, easeOutCubic.
///
/// [delay] staggers a list of children without a timer (it is folded into the
/// animation as an interval, so nothing is left pending). With the platform's
/// reduced-motion setting on, the child simply appears.
class ArsbEntrance extends StatefulWidget {
  const ArsbEntrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = ArsbMotion.entrance,
    this.offset = const Offset(0, ArsbMotion.entranceSlide),
    this.beginScale = 1,
    this.curve = ArsbMotion.entranceCurve,
  });

  /// A banner dropping in from above: from -48 dp, 300 ms.
  const ArsbEntrance.banner({super.key, required this.child})
    : delay = Duration.zero,
      duration = ArsbMotion.banner,
      offset = const Offset(0, -ArsbMotion.bannerSlide),
      beginScale = 1,
      curve = ArsbMotion.entranceCurve;

  /// A badge popping in: fade + scale 0.8 -> 1.0, 150 ms, no travel.
  const ArsbEntrance.pop({super.key, required this.child})
    : delay = Duration.zero,
      duration = const Duration(milliseconds: 150),
      offset = Offset.zero,
      beginScale = 0.8,
      curve = ArsbMotion.entranceCurve;

  final Widget child;
  final Duration delay;
  final Duration duration;
  final Offset offset;
  final double beginScale;
  final Curve curve;

  @override
  State<ArsbEntrance> createState() => _ArsbEntranceState();
}

class _ArsbEntranceState extends State<ArsbEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _t;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final total = widget.delay + widget.duration;
    _controller = AnimationController(vsync: this, duration: total);
    final begin = total.inMicroseconds == 0
        ? 0.0
        : widget.delay.inMicroseconds / total.inMicroseconds;
    _t = CurvedAnimation(
      parent: _controller,
      curve: Interval(begin, 1, curve: widget.curve),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (ArsbMotion.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _t,
      child: AnimatedBuilder(
        animation: _t,
        child: widget.child,
        builder: (context, child) {
          final remaining = 1 - _t.value;
          Widget out = Transform.translate(
            offset: Offset(
              widget.offset.dx * remaining,
              widget.offset.dy * remaining,
            ),
            child: child,
          );
          if (widget.beginScale != 1) {
            out = Transform.scale(
              scale: widget.beginScale + (1 - widget.beginScale) * _t.value,
              child: out,
            );
          }
          return out;
        },
      ),
    );
  }
}
