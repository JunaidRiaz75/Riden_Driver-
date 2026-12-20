// What the check-in sheet's controller does with a LIVENESS verdict: pass leaves
// it waiting; retry / fail mean the reply was not accepted, so it goes back to
// the prompt (mic on) with at least the retry window to try again.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/models/liveness_result.dart';
import 'package:riden_driver_app/services/arsb_checkin_controller.dart';
import 'package:riden_driver_app/services/arsb_voice_player.dart';

import 'support/fake_audio.dart';
import 'support/fake_timers.dart';

class _H {
  _H({int within = 30}) {
    clock = FakeClock();
    timers = FakeTimers(clock: clock);
    controller = ArsbCheckInController(
      request: ArsbCheckInRequest(
        rideId: 'r1',
        text: 'Say maple',
        audioB64: '',
        challengeWord: 'maple',
        respondWithinS: within,
      ),
      recorder: recorder,
      player: ArsbVoicePlayer(backend),
      sendAudio: (_) => true,
      timer: timers.create,
      onClose: closes.add,
      now: clock.call,
    );
  }

  final FakeRecorder recorder = FakeRecorder();
  final FakeAudioBackend backend = FakeAudioBackend();
  late final FakeClock clock;
  late final FakeTimers timers;
  late final ArsbCheckInController controller;
  final List<CheckInClose> closes = [];

  CheckInPhase get phase => controller.phase;

  Future<void> sendReply() async {
    controller.start();
    unawaited(controller.pressMic());
    await pumpEventQueue();
    clock.advance(const Duration(seconds: 2));
    await controller.releaseMic();
    await pumpEventQueue();
  }
}

void main() {
  test('pass: nothing changes, the sheet keeps waiting on the server', () async {
    final h = _H();
    await h.sendReply();
    expect(h.phase, CheckInPhase.sent);
    h.controller.onLiveness(LivenessVerdict.pass);
    expect(h.phase, CheckInPhase.sent);
  });

  test('retry: back to the prompt (mic on) with at least the retry window', () async {
    final h = _H(within: 5);
    await h.sendReply();
    final epoch = h.controller.windowEpoch;
    h.controller.onLiveness(LivenessVerdict.retry);
    expect(h.phase, CheckInPhase.prompt);
    expect(h.controller.hint, isNull);
    expect(h.controller.window, h.controller.retryWindow, reason: 'the 5 s left is topped up');
    expect(h.controller.windowEpoch, greaterThan(epoch));
    expect(h.closes, isEmpty);
  });

  test('fail: also back to the prompt; the sheet stays until the driver continues', () async {
    final h = _H();
    await h.sendReply();
    h.controller.onLiveness(LivenessVerdict.fail);
    expect(h.phase, CheckInPhase.prompt);
    expect(h.closes, isEmpty);
  });

  test('a verdict with no reply waiting (prompt / closed) changes nothing', () async {
    final h = _H();
    h.controller.start();
    h.controller.onLiveness(LivenessVerdict.retry);
    expect(h.phase, CheckInPhase.prompt);
    final window = h.controller.window;
    expect(window, const Duration(seconds: 30));

    h.controller.dismiss();
    h.controller.onLiveness(LivenessVerdict.retry);
    expect(h.closes, [CheckInClose.dismissed]);
  });

  test('a retry never reopens a check-in answered by an I\'m OK tap', () async {
    final h = _H();
    h.controller.start();
    h.controller.confirmByTap();
    expect(h.phase, CheckInPhase.prompt, reason: 'no sendConfirm: stays on the prompt');
    h.controller.onLiveness(LivenessVerdict.retry);
    expect(h.phase, CheckInPhase.prompt);
  });
}
