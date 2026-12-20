import 'package:flutter/material.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_haptics.dart';
import 'package:riden_driver_app/widgets/arsb/arsb_tokens.dart';

/// The green tick micro-interaction: a disc springs from 0.6 to full size
/// (elasticOut), the check strokes itself in, and - unless [holdAtEnd] - the
/// whole thing fades away at the end of [duration].
///
/// Used for "Voice verified", a verified challenge and any quick confirmation.
/// With reduced motion on it shows the finished tick without the spring.
class SuccessTick extends StatefulWidget {
  const SuccessTick({
    super.key,
    this.size = 72,
    this.duration = const Duration(milliseconds: 1200),
    this.holdAtEnd = false,
    this.haptic = true,
    this.onCompleted,
    this.semanticsLabel,
  });

  final double size;
  final Duration duration;

  /// Keep the tick on screen instead of fading it out.
  final bool holdAtEnd;

  /// A medium haptic as the tick lands.
  final bool haptic;

  /// Called once the animation has finished (after the fade, if any).
  final VoidCallback? onCompleted;

  /// Screen-reader text; the tick is decorative when null.
  final String? semanticsLabel;

  @override
  State<SuccessTick> createState() => _SuccessTickState();
}

class _SuccessTickState extends State<SuccessTick>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _started = false;
  bool _notified = false;

  /// True while didChangeDependencies is jumping straight to the end (reduced
  /// motion): the callback then waits for the frame instead of running in
  /// the middle of a build.
  bool _inBuild = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((s) {
        if (s != AnimationStatus.completed || _notified) return;
        _notified = true;
        if (_inBuild) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onCompleted?.call();
          });
        } else {
          widget.onCompleted?.call();
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.haptic) ArsbHaptics.confirm();
    if (ArsbMotion.reduced(context)) {
      _inBuild = true;
      _controller.value = 1;
      _inBuild = false;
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
    final p = ArsbPalette.of(context);
    final reduced = ArsbMotion.reduced(context);
    final tick = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        // Spring over the first 70 %, then rest; fade over the last 20 %.
        final spring = reduced
            ? 1.0
            : Curves.elasticOut.transform((t / 0.7).clamp(0.0, 1.0));
        final scale = 0.6 + 0.4 * spring;
        final draw = reduced ? 1.0 : ((t - 0.1) / 0.45).clamp(0.0, 1.0);
        final fade = (widget.holdAtEnd || reduced)
            ? 1.0
            : (1 - ((t - 0.8) / 0.2).clamp(0.0, 1.0));
        return Opacity(
          opacity: fade,
          child: Transform.scale(
            scale: scale,
            child: CustomPaint(
              size: Size.square(widget.size),
              painter: _TickPainter(
                disc: p.success,
                halo: p.success.withValues(alpha: 0.2),
                progress: Curves.easeOutCubic.transform(draw),
              ),
            ),
          ),
        );
      },
    );
    if (widget.semanticsLabel == null) return ExcludeSemantics(child: tick);
    return Semantics(
      label: widget.semanticsLabel,
      excludeSemantics: true,
      child: tick,
    );
  }
}

class _TickPainter extends CustomPainter {
  _TickPainter({
    required this.disc,
    required this.halo,
    required this.progress,
  });

  final Color disc;
  final Color halo;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c, r, Paint()..color = halo);
    canvas.drawCircle(c, r * 0.78, Paint()..color = disc);

    final path = Path()
      ..moveTo(c.dx - r * 0.30, c.dy + r * 0.02)
      ..lineTo(c.dx - r * 0.08, c.dy + r * 0.24)
      ..lineTo(c.dx + r * 0.34, c.dy - r * 0.20);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = r * 0.16
      ..color = Colors.white;
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * progress), stroke);
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) =>
      old.progress != progress || old.disc != disc || old.halo != halo;
}
