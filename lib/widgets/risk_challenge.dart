import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/risk_challenge_controller.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/models/offer_risk.dart';
import 'package:riden_driver_app/services/risk_challenge_repository.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';
import 'package:riden_driver_app/widgets/otp_pin_input.dart';

/// The risk-challenge interstitial: a full screen (not a sheet) that asks for a
/// 4-digit code before the offer card can be shown. State and rules live in
/// [RiskChallengeController].
class RiskChallengeScreen extends StatelessWidget {
  const RiskChallengeScreen({
    super.key,
    required this.controller,
    required this.reason,
  });

  final RiskChallengeController controller;

  /// The server's `risk_reason`; a neutral line when there is none.
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final c = controller;

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                // The top margin keeps the content clear of the ring.
                padding: const EdgeInsets.fromLTRB(24, 56, 24, 16),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - 72,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ArsbEntrance(
                        child: Column(
                          children: [
                            Icon(
                              Icons.verified_user_rounded,
                              size: 48,
                              color: p.link,
                            ),
                            const SizedBox(height: 16),
                            Semantics(
                              header: true,
                              child: Text(
                                l10n.riskTitle,
                                textAlign: TextAlign.center,
                                style: ArsbType.titleLarge(p.onSurface),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              (reason == null || reason!.isEmpty)
                                  ? l10n.riskFallbackReason
                                  : reason!,
                              textAlign: TextAlign.center,
                              style: ArsbType.bodyMedium(p.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 32),
                      Center(
                        child: Obx(
                          () => OtpPinInput(
                            value: c.code.value,
                            length: c.codeLength,
                            enabled: c.inputEnabled,
                            hasError:
                                c.status.value == RiskChallengeStatus.incorrect,
                            shakeTrigger: c.shake.value,
                            onChanged: c.setCode,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      // One line, always the same height, so nothing jumps.
                      SizedBox(
                        height: 24,
                        child: Center(
                          child: Obx(() => _StatusLine(status: c.status.value)),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Obx(
                        () => Text(
                          l10n.riskAttempt(c.attempt.value, c.maxAttempts),
                          textAlign: TextAlign.center,
                          style: ArsbType.labelSmall(p.onSurfaceVariant),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Obx(
                        () => ArsbButton(
                          label: l10n.riskVerify,
                          loading:
                              c.status.value == RiskChallengeStatus.verifying,
                          onPressed: c.canVerify ? c.verify : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              right: 16,
              child: Obx(
                () => CountdownRing(
                  secondsRemaining: c.secondsRemaining.value,
                  totalSeconds: c.countdownSeconds,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status});

  final RiskChallengeStatus status;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    final String? text = switch (status) {
      RiskChallengeStatus.incorrect => l10n.riskIncorrect,
      RiskChallengeStatus.unavailable => l10n.riskUnavailable,
      RiskChallengeStatus.timeUp => l10n.riskTimesUp,
      RiskChallengeStatus.lockedOut => l10n.riskTooManyAttempts,
      _ => null,
    };
    if (text == null) return const SizedBox.shrink();
    final severe =
        status == RiskChallengeStatus.timeUp ||
        status == RiskChallengeStatus.lockedOut;
    return Semantics(
      liveRegion: true,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: severe
            ? ArsbType.labelLarge(p.error)
            : ArsbType.bodySmall(p.error),
      ),
    );
  }
}

/// Puts the challenge in front of a booking offer.
///
/// With [ArsbUiFlags.riskChallenge] off, a [risk] that is not a challenge, or
/// an offer that was [alreadyVerified], this is just [child]. Otherwise the
/// interstitial shows first and, once the code is right, cross-fades (300 ms)
/// to [child]. A wrong-too-often or timed-out challenge calls [onDeclined] so
/// the host declines the offer.
class RiskChallengeGate extends StatefulWidget {
  const RiskChallengeGate({
    super.key,
    required this.rideId,
    required this.risk,
    required this.child,
    this.alreadyVerified = false,
    this.onVerified,
    this.onDeclined,
    this.repository,
  });

  final String rideId;
  final OfferRisk risk;
  final Widget child;
  final bool alreadyVerified;
  final VoidCallback? onVerified;
  final void Function(RiskDeclineReason reason)? onDeclined;

  /// Defaults to the HTTP repository.
  final RiskChallengeRepository? repository;

  @override
  State<RiskChallengeGate> createState() => _RiskChallengeGateState();
}

class _RiskChallengeGateState extends State<RiskChallengeGate> {
  RiskChallengeController? _controller;
  bool _cleared = false;

  bool get _challenged =>
      ArsbUiFlags.riskChallenge &&
      widget.risk.isChallenge &&
      !widget.alreadyVerified;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(RiskChallengeGate old) {
    super.didUpdateWidget(old);
    if (old.rideId != widget.rideId) {
      _close();
      _cleared = false;
      _open();
    }
  }

  void _open() {
    if (!_challenged) return;
    // This screen owns the controller for exactly as long as the challenge is
    // on screen: its timers start here and are cancelled in [_close].
    _controller = RiskChallengeController(
      rideId: widget.rideId,
      repository: widget.repository ?? HttpRiskChallengeRepository(),
      onVerified: _verified,
      onDeclined: (reason) => widget.onDeclined?.call(reason),
    )..onInit();
  }

  void _close() {
    _controller?.onClose();
    _controller = null;
  }

  void _verified() {
    if (!mounted) return;
    setState(() => _cleared = true);
    widget.onVerified?.call();
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    return AnimatedSwitcher(
      duration: ArsbMotion.reduced(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      child: _cleared
          ? KeyedSubtree(key: const ValueKey('offer'), child: widget.child)
          : RiskChallengeScreen(
              key: const ValueKey('challenge'),
              controller: controller,
              reason: widget.risk.reason,
            ),
    );
  }
}

/// The 8 dp amber dot on a flagged offer card, top-right. Long-pressing it
/// says "Flagged for review". (A 32 dp touch area surrounds the dot.)
class RiskFlagBadge extends StatelessWidget {
  const RiskFlagBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    return Tooltip(
      message: l10n.riskFlagTooltip,
      triggerMode: TooltipTriggerMode.longPress,
      child: Semantics(
        label: l10n.riskFlagTooltip,
        container: true,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: p.warning,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: p.warning.withValues(alpha: 0.5),
                    blurRadius: 4,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
