import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/tip_received.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';

/// "You got a tip!" — the full-screen thank-you for a `tip_received` push.
///
/// Opened from a foreground push, a tap on the system notification (background
/// or cold start) and a tap on the bell entry. The amount is shown big, the
/// screen thanks the driver, and it closes itself after [autoDismiss] (10 s) —
/// or sooner when the driver taps Done, in which case the timer is cancelled.
class TipReceivedScreen extends StatefulWidget {
  const TipReceivedScreen({
    super.key,
    required this.tip,
    this.autoDismiss = defaultAutoDismiss,
    this.playSound = true,
  });

  final TipReceived tip;

  /// How long the screen stays up on its own.
  final Duration autoDismiss;

  /// The notification chime on opening (off in tests).
  final bool playSound;

  static const Duration defaultAutoDismiss = Duration(seconds: 10);

  /// The tip currently on screen, so a second push for the same tip does not
  /// stack a duplicate.
  static String? _openKey;

  /// Opens the celebration for [tip]. Returns false when there is no navigator
  /// to push onto, so the caller can fall back to a snackbar.
  static bool show(TipReceived tip) {
    if (_openKey == tip.key) return true;
    try {
      _openKey = tip.key;
      // Get.to answers null (rather than throwing) when no navigator is
      // attached yet; that is "could not open", and must not leave this tip
      // marked as on screen.
      final pushed = Get.to<void>(
        () => TipReceivedScreen(tip: tip),
        fullscreenDialog: true,
        transition: Transition.fadeIn,
        duration: const Duration(milliseconds: 280),
        preventDuplicates: false, // a second, different tip may stack
      );
      if (pushed == null) {
        _openKey = null;
        return false;
      }
      return true;
    } catch (_) {
      _openKey = null;
      return false;
    }
  }

  @override
  State<TipReceivedScreen> createState() => _TipReceivedScreenState();
}

class _TipReceivedScreenState extends State<TipReceivedScreen> with TickerProviderStateMixin {
  late final AnimationController _confetti;
  late final AnimationController _pop;
  late final AnimationController _countdown;
  Timer? _timer;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _confetti = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
    _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 750))
      ..forward();
    _countdown = AnimationController(vsync: this, duration: widget.autoDismiss)..forward();
    _timer = Timer(widget.autoDismiss, _close);
    HapticFeedback.mediumImpact();
    if (widget.playSound) RidenSnackbar.playTipSound();
  }

  /// Closes THIS route. A screen pushed on top of it meanwhile (an incoming
  /// call, say) must not be popped by our timer, so when we are not the top
  /// route we remove only ourselves.
  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    _timer?.cancel();
    final route = ModalRoute.of(context);
    if (route == null) return;
    if (route.isCurrent) {
      Navigator.of(context).pop();
    } else if (route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _confetti.dispose();
    _pop.dispose();
    _countdown.dispose();
    if (TipReceivedScreen._openKey == widget.tip.key) TipReceivedScreen._openKey = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;
    final tip = widget.tip;
    final amount = tip.amountLabel;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0D0D0D) : const Color(0xFFE7EFFC),
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _confetti,
                builder: (context, _) => CustomPaint(painter: _ConfettiPainter(_confetti.value)),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                // Time left before the screen closes itself.
                AnimatedBuilder(
                  animation: _countdown,
                  builder: (context, _) => LinearProgressIndicator(
                    value: 1 - _countdown.value,
                    minHeight: 3,
                    backgroundColor: Colors.transparent,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      RidenColors.accentCyan.withValues(alpha: 0.7),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ScaleTransition(
                          scale: CurvedAnimation(parent: _pop, curve: Curves.elasticOut),
                          child: Container(
                            width: 96,
                            height: 96,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFFFFD36B), Color(0xFFF5A623)],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFF5A623).withValues(alpha: 0.45),
                                  blurRadius: 34,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: const Icon(Icons.celebration_rounded,
                                color: Colors.white, size: 50),
                          ),
                        ),
                        const SizedBox(height: 28),
                        Text(
                          amount == null ? 'You received a tip!' : 'You got a tip!',
                          textAlign: TextAlign.center,
                          style: AppTypography.h3(secondary),
                        ),
                        if (amount != null) ...[
                          const SizedBox(height: 6),
                          ScaleTransition(
                            scale: CurvedAnimation(parent: _pop, curve: Curves.easeOutBack),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                amount,
                                key: const Key('tip-amount'),
                                style: AppTypography.h1(primary).copyWith(
                                  fontSize: 68,
                                  height: 1.1,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(tip.currency, style: AppTypography.label(secondary)),
                        ],
                        const SizedBox(height: 22),
                        Text(
                          'Thank you for a great ride.\nYour rider really appreciated it.',
                          textAlign: TextAlign.center,
                          style: AppTypography.bodyMedium(secondary).copyWith(height: 1.5),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: RidenPrimaryButton(text: 'Done', onTap: _close),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A light, looping confetti shower. Deterministic (seeded) so it never looks
/// different between frames, and cheap: three dozen small rectangles.
class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);

  /// 0..1, looping.
  final double t;

  static final List<_Piece> _pieces = () {
    final rng = math.Random(11);
    const palette = [
      Color(0xFFF5A623),
      Color(0xFF12C5ED),
      Color(0xFF26A766),
      Color(0xFF7296E4),
      Color(0xFFFFD36B),
    ];
    return List.generate(
      36,
      (i) => _Piece(
        x: rng.nextDouble(),
        speed: 0.5 + rng.nextDouble() * 0.9,
        phase: rng.nextDouble(),
        wobble: 1 + rng.nextInt(3),
        w: 5 + rng.nextDouble() * 5,
        h: 8 + rng.nextDouble() * 6,
        spin: (rng.nextDouble() - 0.5) * 6,
        color: palette[i % palette.length],
      ),
    );
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final p in _pieces) {
      final progress = (t * p.speed + p.phase) % 1.0;
      final y = progress * (size.height + 60) - 30;
      final x = p.x * size.width + math.sin(t * math.pi * 2 * p.wobble + p.phase * 6.28) * 16;
      // Fade out near the bottom so pieces do not pop out of existence.
      final fade = (1 - progress).clamp(0.0, 1.0);
      paint.color = p.color.withValues(alpha: 0.85 * math.min(1.0, fade * 3));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * math.pi * 2 * p.spin);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: p.w, height: p.h),
          const Radius.circular(1.5),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}

class _Piece {
  const _Piece({
    required this.x,
    required this.speed,
    required this.phase,
    required this.wobble,
    required this.w,
    required this.h,
    required this.spin,
    required this.color,
  });

  final double x;
  final double speed;
  final double phase;
  final int wobble;
  final double w;
  final double h;
  final double spin;
  final Color color;
}
