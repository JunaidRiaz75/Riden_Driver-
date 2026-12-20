import 'dart:async';

import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_config.dart';
import 'package:riden_driver_app/services/risk_challenge_repository.dart';

/// Where the verification screen is.
enum RiskChallengeStatus {
  /// Waiting for the four digits.
  entering,

  /// A code is being checked.
  verifying,

  /// The last code was wrong (the boxes have been cleared).
  incorrect,

  /// The last check could not be made (try again; no attempt used).
  unavailable,

  /// Right code: the offer card may be shown.
  verified,

  /// The countdown reached zero.
  timeUp,

  /// The last allowed attempt was wrong.
  lockedOut,
}

/// Why the offer is being declined.
enum RiskDeclineReason { timeUp, tooManyAttempts }

/// State and rules of the risk-challenge interstitial (D-4):
///  * a 4-digit code, at most [maxAttempts] wrong tries ("Attempt N of 3");
///  * a [countdownSeconds] countdown driven by a periodic timer that lives
///    here (started in onInit, cancelled in onClose): at zero the screen says
///    "Time's up" and, [timeUpHold] later, the offer is declined;
///  * a request still in flight at zero is allowed to finish: a right code
///    still verifies, anything else is time-up.
class RiskChallengeController extends GetxController {
  RiskChallengeController({
    required this.rideId,
    required RiskChallengeRepository repository,
    this.codeLength = ArsbUiConfig.riskCodeLength,
    this.maxAttempts = ArsbUiConfig.riskMaxAttempts,
    this.countdownSeconds = ArsbUiConfig.riskCountdownSeconds,
    this.timeUpHold = ArsbUiConfig.riskTimeUpHold,
    this.onVerified,
    this.onDeclined,
    Timer Function(Duration, void Function(Timer)) periodic = Timer.periodic,
    Timer Function(Duration, void Function()) once = Timer.new,
  }) : _repository = repository,
       _periodic = periodic,
       _once = once,
       secondsRemaining = countdownSeconds.obs;

  final String rideId;
  final int codeLength;
  final int maxAttempts;
  final int countdownSeconds;
  final Duration timeUpHold;
  final void Function()? onVerified;
  final void Function(RiskDeclineReason reason)? onDeclined;
  final RiskChallengeRepository _repository;
  final Timer Function(Duration, void Function(Timer)) _periodic;
  final Timer Function(Duration, void Function()) _once;

  final RxString code = ''.obs;
  final Rx<RiskChallengeStatus> status = RiskChallengeStatus.entering.obs;

  /// The attempt the driver is on (1-based).
  final RxInt attempt = 1.obs;
  final RxInt secondsRemaining;

  /// Bumped on every wrong code; the boxes shake when it changes.
  final RxInt shake = 0.obs;

  Timer? _ticker;
  Timer? _holdTimer;
  bool _expiredWhileVerifying = false;

  @override
  void onInit() {
    super.onInit();
    _ticker = _periodic(const Duration(seconds: 1), _tick);
  }

  @override
  void onClose() {
    _ticker?.cancel();
    _holdTimer?.cancel();
    super.onClose();
  }

  bool get inputEnabled =>
      status.value == RiskChallengeStatus.entering ||
      status.value == RiskChallengeStatus.incorrect ||
      status.value == RiskChallengeStatus.unavailable;

  bool get canVerify => inputEnabled && code.value.length == codeLength;

  bool get finished =>
      status.value == RiskChallengeStatus.verified ||
      status.value == RiskChallengeStatus.timeUp ||
      status.value == RiskChallengeStatus.lockedOut;

  /// Sets the typed digits (anything but digits is dropped, extra digits are
  /// cut). Typing clears the "Incorrect code" / "try again" message.
  void setCode(String value) {
    if (!inputEnabled) return;
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    code.value = digits.length > codeLength
        ? digits.substring(0, codeLength)
        : digits;
    if (code.value.isNotEmpty &&
        (status.value == RiskChallengeStatus.incorrect ||
            status.value == RiskChallengeStatus.unavailable)) {
      status.value = RiskChallengeStatus.entering;
    }
  }

  void _tick(Timer timer) {
    if (finished) {
      timer.cancel();
      return;
    }
    if (secondsRemaining.value > 0) secondsRemaining.value--;
    if (secondsRemaining.value > 0) return;
    timer.cancel();
    if (status.value == RiskChallengeStatus.verifying) {
      _expiredWhileVerifying = true; // let the answer in flight decide
    } else {
      _timeUp();
    }
  }

  void _timeUp() {
    status.value = RiskChallengeStatus.timeUp;
    _decideAfterHold(RiskDeclineReason.timeUp);
  }

  void _decideAfterHold(RiskDeclineReason reason) {
    _ticker?.cancel();
    _holdTimer?.cancel();
    _holdTimer = _once(timeUpHold, () => onDeclined?.call(reason));
  }

  /// Checks the typed code. The server's word on what is left
  /// (`locked`, `attempts_remaining`) wins over the app's own count.
  Future<void> verify() async {
    if (!canVerify) return;
    final typed = code.value;
    status.value = RiskChallengeStatus.verifying;
    final repo = _repository;
    final result = repo is DetailedRiskChallengeRepository
        ? await repo.verifyDetailed(rideId: rideId, code: typed)
        : RiskVerifyResult(await repo.verify(rideId: rideId, code: typed));
    if (isClosed || finished) return;
    final outcome = result.outcome;

    if (outcome == RiskVerifyOutcome.verified) {
      status.value = RiskChallengeStatus.verified;
      _ticker?.cancel();
      onVerified?.call();
      return;
    }

    if (_expiredWhileVerifying || outcome == RiskVerifyOutcome.expired) {
      _timeUp();
      return;
    }

    if (outcome == RiskVerifyOutcome.unavailable) {
      status.value = RiskChallengeStatus.unavailable;
      return;
    }

    // incorrect or locked
    code.value = '';
    shake.value++;
    final remaining = result.attemptsRemaining;
    final lockedOut = outcome == RiskVerifyOutcome.locked ||
        (remaining != null ? remaining <= 0 : attempt.value >= maxAttempts);
    if (lockedOut) {
      status.value = RiskChallengeStatus.lockedOut;
      _decideAfterHold(RiskDeclineReason.tooManyAttempts);
    } else {
      attempt.value = remaining != null
          ? (maxAttempts - remaining + 1).clamp(1, maxAttempts)
          : attempt.value + 1;
      status.value = RiskChallengeStatus.incorrect;
    }
  }
}
