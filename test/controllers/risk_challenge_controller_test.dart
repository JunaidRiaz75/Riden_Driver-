import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/controllers/risk_challenge_controller.dart';
import 'package:riden_driver_app/services/risk_challenge_repository.dart';

import '../support/fake_periodic.dart';

class _Repo implements RiskChallengeRepository {
  _Repo(this.outcomes);
  final List<RiskVerifyOutcome> outcomes;
  final List<String> codes = [];
  Completer<RiskVerifyOutcome>? hold;

  @override
  Future<RiskVerifyOutcome> verify({required String rideId, required String code}) {
    codes.add(code);
    if (hold != null) return hold!.future;
    return Future.value(outcomes.isEmpty ? RiskVerifyOutcome.verified : outcomes.removeAt(0));
  }
}

class _FakeOnce implements Timer {
  _FakeOnce(this.duration, this.callback);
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

void main() {
  late FakePeriodicFactory periodic;
  late List<_FakeOnce> onces;
  late int verified;
  late List<RiskDeclineReason> declined;

  RiskChallengeController make(_Repo repo, {int countdown = 30}) {
    periodic = FakePeriodicFactory();
    onces = [];
    verified = 0;
    declined = [];
    final c = RiskChallengeController(
      rideId: 'r1',
      repository: repo,
      countdownSeconds: countdown,
      onVerified: () => verified++,
      onDeclined: declined.add,
      periodic: periodic.call,
      once: (d, cb) {
        final t = _FakeOnce(d, cb);
        onces.add(t);
        return t;
      },
    );
    c.onInit();
    return c;
  }

  void tick(int n) {
    for (var i = 0; i < n; i++) {
      periodic.last.fire();
    }
  }

  test('starts at attempt 1 of 3, 30 seconds, nothing typed', () {
    final c = make(_Repo([]));
    expect(c.attempt.value, 1);
    expect(c.maxAttempts, 3);
    expect(c.secondsRemaining.value, 30);
    expect(c.codeLength, 4);
    expect(c.code.value, '');
    expect(c.status.value, RiskChallengeStatus.entering);
    expect(c.canVerify, isFalse);
    expect(periodic.created.single.period, const Duration(seconds: 1));
  });

  group('typing', () {
    test('digits only, cut to four', () {
      final c = make(_Repo([]));
      c.setCode('1a2b');
      expect(c.code.value, '12');
      c.setCode('123456');
      expect(c.code.value, '1234');
      expect(c.canVerify, isTrue);
      c.setCode('12');
      expect(c.canVerify, isFalse);
    });

    test('a pasted code with spaces and dashes is cleaned', () {
      final c = make(_Repo([]));
      c.setCode('1 2-3 4');
      expect(c.code.value, '1234');
    });
  });

  group('verifying', () {
    test('right code: verified, ticker stopped, onVerified once', () async {
      final c = make(_Repo([RiskVerifyOutcome.verified]));
      c.setCode('1234');
      await c.verify();
      expect(c.status.value, RiskChallengeStatus.verified);
      expect(verified, 1);
      expect(periodic.last.cancelled, isTrue);
    });

    test('verify does nothing until all digits are in', () async {
      final repo = _Repo([]);
      final c = make(repo);
      c.setCode('12');
      await c.verify();
      expect(repo.codes, isEmpty);
    });

    test('wrong code: boxes cleared, shake bumped, "Attempt 2"', () async {
      final c = make(_Repo([RiskVerifyOutcome.incorrect]));
      c.setCode('0000');
      final shake0 = c.shake.value;
      await c.verify();
      expect(c.status.value, RiskChallengeStatus.incorrect);
      expect(c.code.value, '');
      expect(c.shake.value, shake0 + 1);
      expect(c.attempt.value, 2);
      expect(c.inputEnabled, isTrue);
    });

    test('typing after a wrong code clears the error', () async {
      final c = make(_Repo([RiskVerifyOutcome.incorrect]));
      c.setCode('0000');
      await c.verify();
      c.setCode('1');
      expect(c.status.value, RiskChallengeStatus.entering);
    });

    test('three wrong codes lock out and decline after the hold', () async {
      final c = make(_Repo([RiskVerifyOutcome.incorrect, RiskVerifyOutcome.incorrect, RiskVerifyOutcome.incorrect]));
      for (var i = 0; i < 3; i++) {
        c.setCode('9999');
        await c.verify();
      }
      expect(c.status.value, RiskChallengeStatus.lockedOut);
      expect(c.attempt.value, 3);
      expect(c.inputEnabled, isFalse);
      expect(declined, isEmpty);
      onces.single.fire();
      expect(declined, [RiskDeclineReason.tooManyAttempts]);
    });

    test('an unavailable check uses no attempt and can be retried', () async {
      final c = make(_Repo([RiskVerifyOutcome.unavailable, RiskVerifyOutcome.verified]));
      c.setCode('1234');
      await c.verify();
      expect(c.status.value, RiskChallengeStatus.unavailable);
      expect(c.attempt.value, 1);
      expect(c.code.value, '1234'); // kept, so a retry is one tap
      expect(c.canVerify, isTrue);
      await c.verify();
      expect(c.status.value, RiskChallengeStatus.verified);
    });

    test('a finished challenge ignores further input', () async {
      final c = make(_Repo([RiskVerifyOutcome.verified]));
      c.setCode('1234');
      await c.verify();
      c.setCode('0000');
      expect(c.code.value, '1234');
      await c.verify();
      expect(verified, 1);
    });
  });

  group('the 30-second countdown', () {
    test('counts down once a second', () {
      final c = make(_Repo([]));
      tick(5);
      expect(c.secondsRemaining.value, 25);
    });

    test('at zero: "Time\'s up", then the offer is declined after the hold', () {
      final c = make(_Repo([]));
      tick(30);
      expect(c.secondsRemaining.value, 0);
      expect(c.status.value, RiskChallengeStatus.timeUp);
      expect(c.inputEnabled, isFalse);
      expect(declined, isEmpty);
      expect(onces.single.duration, const Duration(milliseconds: 1500));
      onces.single.fire();
      expect(declined, [RiskDeclineReason.timeUp]);
    });

    test('typing does not stop the clock', () {
      final c = make(_Repo([]));
      c.setCode('12');
      tick(10);
      expect(c.secondsRemaining.value, 20);
    });

    test('a verified challenge stops the clock and never declines', () async {
      final c = make(_Repo([RiskVerifyOutcome.verified]));
      c.setCode('1234');
      await c.verify();
      tick(40);
      expect(c.status.value, RiskChallengeStatus.verified);
      expect(declined, isEmpty);
    });

    test('a request in flight at zero is allowed to finish: right code wins', () async {
      final repo = _Repo([])..hold = Completer<RiskVerifyOutcome>();
      final c = make(repo);
      c.setCode('1234');
      final done = c.verify();
      tick(30);
      expect(c.status.value, RiskChallengeStatus.verifying);
      repo.hold!.complete(RiskVerifyOutcome.verified);
      await done;
      expect(c.status.value, RiskChallengeStatus.verified);
      expect(declined, isEmpty);
    });

    test('a request in flight at zero that comes back wrong is time-up', () async {
      final repo = _Repo([])..hold = Completer<RiskVerifyOutcome>();
      final c = make(repo);
      c.setCode('1234');
      final done = c.verify();
      tick(30);
      repo.hold!.complete(RiskVerifyOutcome.incorrect);
      await done;
      expect(c.status.value, RiskChallengeStatus.timeUp);
      onces.single.fire();
      expect(declined, [RiskDeclineReason.timeUp]);
    });
  });

  test('closing cancels the ticker and the hold timer', () {
    final c = make(_Repo([]));
    tick(30);
    c.onClose();
    expect(periodic.last.cancelled, isTrue);
    expect(onces.single.cancelled, isTrue);
  });
}
