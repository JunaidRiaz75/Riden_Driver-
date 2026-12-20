import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/controllers/liveness_flow_controller.dart';
import 'package:riden_driver_app/models/liveness_result.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this.callback);
  final Duration duration;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;

  void fire() {
    if (cancelled || fired) return;
    fired = true;
    callback();
  }

  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled && !fired;
  @override
  int get tick => fired ? 1 : 0;
}

const _retry = LivenessResult(LivenessVerdict.retry, reason: 'Too noisy');
const _pass = LivenessResult(LivenessVerdict.pass);
const _fail = LivenessResult(LivenessVerdict.fail);

void main() {
  late List<_FakeTimer> timers;
  late int verified, retries, escalations;

  LivenessFlowController make({int max = 3}) {
    timers = [];
    verified = retries = escalations = 0;
    return LivenessFlowController(
      maxAttempts: max,
      onVerified: () => verified++,
      onRetryRequested: () => retries++,
      onEscalate: () => escalations++,
      timer: (d, cb) {
        final t = _FakeTimer(d, cb);
        timers.add(t);
        return t;
      },
    );
  }

  test('starts recording on attempt 1 of 3', () {
    final c = make();
    expect(c.phase.value, LivenessPhase.recording);
    expect(c.attempt.value, 1);
    expect(c.maxAttempts, 3);
  });

  test('pass: verified, held 1.5 s, then onVerified once', () {
    final c = make();
    c.submit(_pass);
    expect(c.phase.value, LivenessPhase.verified);
    expect(verified, 0);
    expect(timers.single.duration, const Duration(milliseconds: 1500));
    timers.single.fire();
    expect(c.phase.value, LivenessPhase.done);
    expect(verified, 1);
    timers.single.fire(); // a second fire is a no-op
    expect(verified, 1);
  });

  test('retry: the sheet phase with the reason; Try Again starts attempt 2', () {
    final c = make();
    c.submit(_retry);
    expect(c.phase.value, LivenessPhase.retry);
    expect(c.reason.value, 'Too noisy');
    expect(c.nextAttempt, 2);
    c.tryAgain();
    expect(c.attempt.value, 2);
    expect(c.phase.value, LivenessPhase.recording);
    expect(c.reason.value, isNull);
    expect(retries, 1);
  });

  test('retry, retry, then a retry on the 3rd attempt is a failure', () {
    final c = make();
    c.submit(_retry);
    c.tryAgain();
    c.submit(_retry);
    expect(c.nextAttempt, 3);
    c.tryAgain();
    expect(c.attempt.value, 3);
    c.submit(_retry);
    expect(c.phase.value, LivenessPhase.failed);
    c.escalate();
    expect(c.phase.value, LivenessPhase.done);
    expect(escalations, 1);
  });

  test('a fail result escalates at once, whatever the attempt', () {
    final c = make();
    c.submit(_fail);
    expect(c.phase.value, LivenessPhase.failed);
    c.escalate();
    expect(escalations, 1);
  });

  test('pass on the 3rd attempt still passes', () {
    final c = make();
    c.submit(_retry);
    c.tryAgain();
    c.submit(_retry);
    c.tryAgain();
    c.submit(_pass);
    expect(c.phase.value, LivenessPhase.verified);
  });

  test('an unreadable result counts as a retry with no reason', () {
    final c = make();
    c.submit(null);
    expect(c.phase.value, LivenessPhase.retry);
    expect(c.reason.value, isNull);
  });

  test('a single-attempt flow fails on its first retry', () {
    final c = make(max: 1);
    c.submit(_retry);
    expect(c.phase.value, LivenessPhase.failed);
  });

  test('submissions outside "recording" are ignored', () {
    final c = make();
    c.submit(_retry);
    c.submit(_pass); // the retry sheet is up: no verdict can arrive now
    expect(c.phase.value, LivenessPhase.retry);
    c.tryAgain();
    c.tryAgain(); // not in the retry phase any more
    expect(c.attempt.value, 2);
    expect(retries, 1);
  });

  test('escalate and tryAgain only work in their phases', () {
    final c = make();
    c.escalate();
    c.tryAgain();
    expect(escalations, 0);
    expect(retries, 0);
    expect(c.attempt.value, 1);
  });

  test('closing cancels the verified hold', () {
    final c = make();
    c.submit(_pass);
    c.onClose();
    expect(timers.single.cancelled, isTrue);
  });

  test('reset starts a new check-in', () {
    final c = make();
    c.submit(_retry);
    c.tryAgain();
    c.submit(_pass);
    c.reset();
    expect(c.attempt.value, 1);
    expect(c.phase.value, LivenessPhase.recording);
    expect(timers.single.cancelled, isTrue);
  });
}
