import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/liveness_flow_controller.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';

/// Wraps the voice check-in UI and adds the liveness feedback on top of it:
///
///  * pass  - a green tick and "Voice verified" over the check-in, which
///    continues by itself after [LivenessFlowController.verifiedHold];
///  * retry - an amber sheet that cannot be dismissed, with the server's
///    reason, "Attempt N of M" and "Try Again";
///  * fail  - a red-accented sheet that cannot be dismissed: "Unable to verify
///    voice", escalated to dispatch, and "Continue".
///
/// With [ArsbUiFlags.livenessFeedback] off this is just [child].
class LivenessFeedbackHost extends StatefulWidget {
  const LivenessFeedbackHost({
    super.key,
    required this.controller,
    required this.child,
  });

  final LivenessFlowController controller;
  final Widget child;

  @override
  State<LivenessFeedbackHost> createState() => _LivenessFeedbackHostState();
}

class _LivenessFeedbackHostState extends State<LivenessFeedbackHost> {
  Worker? _worker;

  @override
  void initState() {
    super.initState();
    if (!ArsbUiFlags.livenessFeedback) return;
    _worker = ever<LivenessPhase>(widget.controller.phase, _onPhase);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onPhase(widget.controller.phase.value);
    });
  }

  @override
  void dispose() {
    _worker?.dispose();
    super.dispose();
  }

  void _onPhase(LivenessPhase phase) {
    if (!mounted) return;
    switch (phase) {
      case LivenessPhase.retry:
        _showRetry();
      case LivenessPhase.failed:
        _showFail();
      case LivenessPhase.recording:
      case LivenessPhase.verified:
      case LivenessPhase.done:
        break;
    }
  }

  Future<void> _showRetry() {
    final c = widget.controller;
    final reason = c.reason.value;
    final next = c.nextAttempt;
    return showArsbSheet<void>(
      context: context,
      dismissible: false,
      accent: ArsbPalette.of(context).warning,
      builder: (sheet) => LivenessRetrySheetBody(
        reason: reason,
        attempt: next,
        total: c.maxAttempts,
        onTryAgain: () {
          Navigator.of(sheet).pop();
          c.tryAgain();
        },
      ),
    );
  }

  Future<void> _showFail() {
    final c = widget.controller;
    return showArsbSheet<void>(
      context: context,
      dismissible: false,
      accent: ArsbPalette.of(context).error,
      builder: (sheet) => LivenessFailSheetBody(
        onContinue: () {
          Navigator.of(sheet).pop();
          c.escalate();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ArsbUiFlags.livenessFeedback) return widget.child;
    // passthrough: the child keeps the constraints it is given (it fills a
    // bounded area, or sizes to its content when the host sits in an
    // unbounded one such as the bottom-anchored check-in sheet), and the tick
    // covers exactly the child.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: Obx(
            () => widget.controller.phase.value == LivenessPhase.verified
                ? const LivenessVerifiedOverlay()
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

/// The tick + "Voice verified" laid over the check-in.
class LivenessVerifiedOverlay extends StatelessWidget {
  const LivenessVerifiedOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      label: l10n.livenessVerified,
      excludeSemantics: true,
      child: ArsbEntrance(
        offset: Offset.zero,
        child: Material(
          color: p.sheet.withValues(alpha: 0.88),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SuccessTick(
                  size: 96,
                  duration: Duration(milliseconds: 400),
                  holdAtEnd: true,
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.successContainer,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: p.success.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    l10n.livenessVerified,
                    style: ArsbType.labelLarge(p.onSuccessContainer),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Body of the retry sheet (also placed directly by the gallery and tests).
class LivenessRetrySheetBody extends StatelessWidget {
  const LivenessRetrySheetBody({
    super.key,
    required this.reason,
    required this.attempt,
    required this.total,
    required this.onTryAgain,
  });

  /// The server's sentence; a gentle fallback when there is none.
  final String? reason;
  final int attempt;
  final int total;
  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArsbEntrance(
          child: Column(
            children: [
              _IconDisc(
                icon: Icons.mic_none_rounded,
                color: p.warning,
                fill: p.warningContainer,
              ),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text(
                  l10n.livenessRetryTitle,
                  textAlign: TextAlign.center,
                  style: ArsbType.titleMedium(p.onSurface),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                (reason == null || reason!.isEmpty)
                    ? l10n.livenessRetryFallbackReason
                    : reason!,
                textAlign: TextAlign.center,
                style: ArsbType.bodyMedium(p.onSurface),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.livenessAttempt(attempt, total),
                textAlign: TextAlign.center,
                style: ArsbType.bodySmall(p.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        ArsbButton(label: l10n.livenessTryAgain, onPressed: onTryAgain),
      ],
    );
  }
}

/// Body of the escalation sheet. Serious, not alarming: the error colour is
/// only on the icon and the title; the body is the ordinary text colour and
/// the button is the ordinary primary.
class LivenessFailSheetBody extends StatelessWidget {
  const LivenessFailSheetBody({super.key, required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final p = ArsbPalette.of(context);
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArsbEntrance(
          child: Column(
            children: [
              _IconDisc(
                icon: Icons.mic_off_rounded,
                color: p.error,
                fill: p.errorContainer,
              ),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text(
                  l10n.livenessFailTitle,
                  textAlign: TextAlign.center,
                  style: ArsbType.titleMedium(p.error),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                l10n.livenessFailBody,
                textAlign: TextAlign.center,
                style: ArsbType.bodyMedium(p.onSurface),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        ArsbButton(label: l10n.commonContinue, onPressed: onContinue),
      ],
    );
  }
}

class _IconDisc extends StatelessWidget {
  const _IconDisc({
    required this.icon,
    required this.color,
    required this.fill,
  });

  final IconData icon;
  final Color color;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(shape: BoxShape.circle, color: fill),
      child: Icon(icon, color: color, size: 26),
    );
  }
}
