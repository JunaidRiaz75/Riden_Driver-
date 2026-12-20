import 'dart:async';

import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_config.dart';
import 'package:riden_driver_app/models/liveness_result.dart';

/// Where a voice check-in is in its liveness attempts.
enum LivenessPhase {
  /// Waiting for / recording an attempt.
  recording,

  /// Passed: the "Voice verified" tick is up.
  verified,

  /// Asked to try again (the retry sheet).
  retry,

  /// Failed for good (the escalation sheet).
  failed,

  /// The flow is finished (verified and held, or escalated and handed on).
  done,
}

/// The attempt state machine for D-2.
///
/// A recording's result is fed to [submit]:
///  * `pass`  -> [LivenessPhase.verified], held for [verifiedHold], then
///    [onVerified] runs and the phase becomes done;
///  * `retry` -> the retry sheet, until the last attempt; a retry on the last
///    attempt is a failure;
///  * `fail`  -> the escalation sheet at once;
///  * an unreadable result (null) counts as a retry with no reason.
///
/// [tryAgain] (the retry sheet's button) starts the next attempt and calls
/// [onRetryRequested] so the host re-opens the recorder; [escalate] (the fail
/// sheet's button) calls [onEscalate], which navigates to the existing
/// escalation screen. The controller owns no UI.
class LivenessFlowController extends GetxController {
  LivenessFlowController({
    this.maxAttempts = ArsbUiConfig.livenessMaxAttempts,
    this.verifiedHold = ArsbUiConfig.livenessVerifiedHold,
    this.onVerified,
    this.onRetryRequested,
    this.onEscalate,
    Timer Function(Duration, void Function()) timer = Timer.new,
  }) : assert(maxAttempts >= 1),
       _timer = timer;

  final int maxAttempts;
  final Duration verifiedHold;
  final void Function()? onVerified;
  final void Function()? onRetryRequested;
  final void Function()? onEscalate;
  final Timer Function(Duration, void Function()) _timer;

  /// The attempt being recorded (1-based).
  final RxInt attempt = 1.obs;
  final Rx<LivenessPhase> phase = LivenessPhase.recording.obs;

  /// The server's sentence for the current retry / failure.
  final RxnString reason = RxnString();

  Timer? _holdTimer;

  @override
  void onClose() {
    _holdTimer?.cancel();
    super.onClose();
  }

  /// The attempt number the retry sheet announces: the one "Try Again" starts.
  int get nextAttempt => (attempt.value + 1).clamp(1, maxAttempts);

  /// Feed in what M-02 answered for the attempt just recorded.
  void submit(LivenessResult? result) {
    if (phase.value != LivenessPhase.recording) return;
    reason.value = result?.reason;
    switch (result?.verdict) {
      case LivenessVerdict.pass:
        phase.value = LivenessPhase.verified;
        _holdTimer?.cancel();
        _holdTimer = _timer(verifiedHold, _finishVerified);
      case LivenessVerdict.fail:
        phase.value = LivenessPhase.failed;
      case LivenessVerdict.retry:
      case null:
        phase.value = attempt.value >= maxAttempts
            ? LivenessPhase.failed
            : LivenessPhase.retry;
    }
  }

  void _finishVerified() {
    if (phase.value != LivenessPhase.verified) return;
    phase.value = LivenessPhase.done;
    onVerified?.call();
  }

  /// The retry sheet's "Try Again".
  void tryAgain() {
    if (phase.value != LivenessPhase.retry) return;
    attempt.value = nextAttempt;
    reason.value = null;
    phase.value = LivenessPhase.recording;
    onRetryRequested?.call();
  }

  /// The fail sheet's "Continue".
  void escalate() {
    if (phase.value != LivenessPhase.failed) return;
    phase.value = LivenessPhase.done;
    onEscalate?.call();
  }

  /// Starts over (a new check-in).
  void reset() {
    _holdTimer?.cancel();
    attempt.value = 1;
    reason.value = null;
    phase.value = LivenessPhase.recording;
  }
}
