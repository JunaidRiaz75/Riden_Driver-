import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/services/arsb_checkin_controller.dart';
import 'package:riden_driver_app/services/arsb_voice_player.dart';

import 'support/fake_audio.dart';
import 'support/fake_timers.dart';

ArsbCheckInRequest request({
  String text = 'Riden safety check. Please say maple.',
  String audio = '',
  String word = 'maple',
  int within = 30,
}) =>
    ArsbCheckInRequest(
      rideId: 'r1',
      text: text,
      audioB64: audio,
      challengeWord: word,
      respondWithinS: within,
    );

class Harness {
  Harness({ArsbCheckInRequest? req, this.sendOk = true, this.confirmOk = true}) {
    clock = FakeClock();
    timers = FakeTimers(clock: clock);
    controller = ArsbCheckInController(
      request: req ?? request(),
      recorder: recorder,
      player: ArsbVoicePlayer(backend),
      sendAudio: (wav) {
        sent.add(wav);
        return sendOk;
      },
      sendConfirm: () {
        confirms++;
        return confirmOk;
      },
      timer: timers.create,
      onClose: closes.add,
      now: clock.call,
      language: 'en-CA',
    );
  }

  final FakeRecorder recorder = FakeRecorder();
  final FakeAudioBackend backend = FakeAudioBackend();
  late final FakeClock clock;
  late final FakeTimers timers;
  late final ArsbCheckInController controller;
  final List<Uint8List> sent = [];
  final List<CheckInClose> closes = [];
  bool sendOk;
  bool confirmOk;
  int confirms = 0;

  CheckInPhase get phase => controller.phase;

  Future<void> settle() => pumpEventQueue();

  /// Press the mic and let the recorder open.
  Future<void> press() async {
    unawaited(controller.pressMic());
    await settle();
  }

  /// Hold for [d] then lift the finger.
  Future<void> holdFor(Duration d) async {
    await press();
    clock.advance(d);
    await controller.releaseMic();
    await settle();
  }

  FakeTimer timerWith(Duration delay) => timers.active.firstWhere((t) => t.delay == delay);
}

void main() {
  group('starting', () {
    test('plays the prompt and arms the response window', () async {
      final h = Harness(req: request(audio: base64Encode([1, 2, 3]), within: 45));
      h.controller.start();
      await h.settle();

      expect(h.backend.played.single.bytes, [1, 2, 3]);
      expect(h.timers.active.single.delay, const Duration(seconds: 45));
      expect(h.phase, CheckInPhase.prompt);
    });

    test('with no audio the phone reads the text, in the driver\'s language', () async {
      final h = Harness(req: request(text: 'Say maple'));
      h.controller.start();
      await h.settle();
      expect(h.backend.spoken.single.text, 'Say maple');
      expect(h.backend.spoken.single.language, 'en-CA');
    });

    test('a prompt that cannot be played falls back to the text', () async {
      final h = Harness(req: request(text: 'Say maple', audio: base64Encode([9])));
      h.backend.playError = StateError('ogg');
      h.controller.start();
      await h.settle();
      expect(h.backend.spoken.single.text, 'Say maple');
    });
  });

  group('replying by voice', () {
    test('hold, speak, release: the WAV is sent and we wait for the server', () async {
      final h = Harness();
      h.controller.start();
      await h.holdFor(const Duration(seconds: 2));

      expect(h.recorder.log, containsAllInOrder(['access', 'start', 'stop']));
      expect(h.sent, hasLength(1));
      expect(h.sent.single, h.recorder.captured);
      expect(h.phase, CheckInPhase.sent);
      // No "grace" timer for a spoken reply: only the response window runs.
      expect(h.timers.active.map((t) => t.delay), [const Duration(seconds: 30)]);
      expect(h.closes, isEmpty);
    });

    test('the prompt is silenced before the mic opens', () async {
      final h = Harness();
      h.controller.start();
      await h.settle();
      final stopsBefore = h.backend.stops;
      await h.press();
      expect(h.backend.stops, greaterThan(stopsBefore));
      expect(h.phase, CheckInPhase.recording);
    });

    test('recording is capped at 5 seconds even if the button is still held', () async {
      final h = Harness();
      h.controller.start();
      await h.press();
      expect(h.phase, CheckInPhase.recording);
      expect(h.timers.active.map((t) => t.delay), contains(const Duration(seconds: 5)));

      h.timerWith(const Duration(seconds: 5)).fire(); // the cap
      await h.settle();

      expect(h.sent, hasLength(1));
      expect(h.phase, CheckInPhase.sent);
      expect(h.recorder.count('stop'), 1);

      // The finger finally lifts: nothing more happens.
      await h.controller.releaseMic();
      await h.settle();
      expect(h.sent, hasLength(1));
      expect(h.recorder.count('stop'), 1);
    });

    test('a release and the cap landing together send only once', () async {
      final h = Harness();
      h.controller.start();
      await h.press();
      h.clock.advance(const Duration(seconds: 5));
      final cap = h.timerWith(const Duration(seconds: 5));
      unawaited(h.controller.releaseMic());
      cap.fire();
      await h.settle();
      expect(h.sent, hasLength(1));
      expect(h.recorder.count('stop'), 1);
    });

    test('an accidental tap is not a reply', () async {
      final h = Harness();
      h.controller.start();
      await h.holdFor(const Duration(milliseconds: 200));

      expect(h.sent, isEmpty);
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, contains('Hold the button'));
      expect(h.recorder.count('stop'), 1, reason: 'the recorder is closed');
    });

    test('exactly the minimum hold counts', () async {
      final h = Harness();
      h.controller.start();
      await h.holdFor(h.controller.minRecording);
      expect(h.sent, hasLength(1));
    });

    test('a recording with nothing usable is not sent', () async {
      final h = Harness();
      h.recorder.captured = null;
      h.controller.start();
      await h.holdFor(const Duration(seconds: 2));
      expect(h.sent, isEmpty);
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, isNotNull);
    });

    test('if the reply cannot be sent the driver can try again', () async {
      final h = Harness(sendOk: false);
      h.controller.start();
      await h.holdFor(const Duration(seconds: 2));
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, contains('send'));

      h.sendOk = true;
      await h.holdFor(const Duration(seconds: 2));
      expect(h.phase, CheckInPhase.sent);
      expect(h.sent, hasLength(2));
    });

    test('a mic that will not open leaves the prompt up with a message', () async {
      final h = Harness();
      h.recorder.startThrows = true;
      h.controller.start();
      await h.press();
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, contains('microphone'));
      expect(h.sent, isEmpty);
    });

    test('lifting the finger before the mic has opened is a tap', () async {
      final h = Harness();
      final gate = Completer<void>();
      h.recorder.startGate = gate;
      h.controller.start();
      unawaited(h.controller.pressMic());
      await h.settle(); // waiting inside recorder.start()
      await h.controller.releaseMic();
      gate.complete();
      await h.settle();

      expect(h.phase, CheckInPhase.prompt);
      expect(h.recorder.count('cancel'), greaterThanOrEqualTo(1));
      expect(h.sent, isEmpty);
      expect(h.controller.hint, contains('Hold the button'));
    });

    test('the OS permission dialog taking the touch asks for a second press', () async {
      final h = Harness();
      final gate = Completer<void>();
      h.recorder.accessGate = gate;
      h.controller.start();
      unawaited(h.controller.pressMic());
      await h.settle(); // the system dialog is up
      await h.controller.releaseMic(); // the touch is cancelled
      gate.complete();
      await h.settle(); // permission granted

      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, contains('ready'));
      expect(h.recorder.count('start'), 0);
      expect(h.sent, isEmpty);

      // The second press goes straight through.
      h.recorder.accessGate = null;
      await h.holdFor(const Duration(seconds: 2));
      expect(h.sent, hasLength(1));
    });

    test('pressing again while recording or after sending does nothing', () async {
      final h = Harness();
      h.controller.start();
      await h.press();
      await h.press();
      expect(h.recorder.count('start'), 1);

      h.clock.advance(const Duration(seconds: 2));
      await h.controller.releaseMic();
      await h.settle();
      expect(h.phase, CheckInPhase.sent);
      await h.press();
      expect(h.recorder.count('start'), 1);
    });
  });

  group('the server\'s answer to a spoken reply', () {
    test('a correct reply gets NO answer: the sheet keeps waiting, with no green check', () async {
      final h = Harness();
      h.controller.start();
      await h.holdFor(const Duration(seconds: 2));

      // Well past the old 8 s "grace": still waiting, still open.
      h.clock.advance(const Duration(seconds: 12));
      expect(h.phase, CheckInPhase.sent);
      expect(h.closes, isEmpty);
      expect(h.timers.active.where((t) => t.delay == const Duration(seconds: 8)), isEmpty);
    });

    test('only when the whole window has elapsed does it end, neutrally', () async {
      final h = Harness(req: request(within: 30));
      h.controller.start();
      await h.holdFor(const Duration(seconds: 2));

      h.timerWith(const Duration(seconds: 30)).fire(); // the window runs out
      expect(h.phase, CheckInPhase.ended, reason: '"Check-in ended", not "Thanks"');
      expect(h.phase, isNot(CheckInPhase.confirmed));
      expect(h.closes, isEmpty);

      h.timerWith(h.controller.endedHold).fire();
      expect(h.closes, [CheckInClose.ended]);
      expect(h.closes, isNot(contains(CheckInClose.confirmed)));
    });

    test('a NUDGE after a spoken reply is an objection: back to the prompt, mic enabled', () async {
      final h = Harness();
      h.controller.start();
      await h.holdFor(const Duration(seconds: 2));
      expect(h.phase, CheckInPhase.sent);

      h.controller.onNudge(ArsbNudge(
        text: 'Sorry, I didn\'t catch that.',
        audioB64: base64Encode([5]),
        retry: true,
      ));
      await h.settle();

      expect(h.phase, CheckInPhase.prompt, reason: 'NOT confirmed');
      expect(h.controller.nudgeText, 'Sorry, I didn\'t catch that.');
      expect(h.backend.played.last.bytes, [5], reason: 'the nudge audio is played');
      expect(h.closes, isEmpty);

      // ...and the driver can answer again.
      h.sendOk = true;
      await h.holdFor(const Duration(seconds: 2));
      expect(h.sent, hasLength(2));
      expect(h.phase, CheckInPhase.sent);
    });

    test('"Please also say the word…" and a prompt replay behave the same way', () async {
      for (final nudge in [
        const ArsbNudge(text: 'Please also say the word "maple".', audioB64: ''),
        const ArsbNudge(text: 'Riden safety check. Please say maple.', audioB64: '', replay: true),
      ]) {
        final h = Harness();
        h.controller.start();
        await h.holdFor(const Duration(seconds: 2));
        h.controller.onNudge(nudge);
        await h.settle();
        expect(h.phase, CheckInPhase.prompt);
        expect(h.controller.nudgeText, nudge.text);
        expect(h.backend.spoken.map((e) => e.text), contains(nudge.text));
        expect(h.closes, isEmpty);
      }
    });

    test('an empty NUDGE after a reply still asks them to try again', () async {
      final h = Harness();
      h.controller.start();
      await h.holdFor(const Duration(seconds: 2));
      h.controller.onNudge(const ArsbNudge(text: '', audioB64: ''));
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, contains('again'));
    });

    test('a retry gets at least 15 s even if the window was nearly spent', () async {
      final h = Harness(req: request(within: 30));
      h.controller.start();
      await h.holdFor(const Duration(seconds: 2));
      h.clock.advance(const Duration(seconds: 24)); // 6 s of the 30 s left
      final epoch = h.controller.windowEpoch;
      final old = h.timerWith(const Duration(seconds: 30));

      h.controller.onNudge(const ArsbNudge(text: 'Sorry, I didn\'t catch that.', audioB64: '', retry: true));

      expect(old.cancelled, isTrue);
      expect(h.controller.window, h.controller.retryWindow);
      expect(h.controller.windowEpoch, epoch + 1);
      expect(h.timers.active.map((t) => t.delay), contains(h.controller.retryWindow));
    });

    test('a retry leaves a long remaining window alone', () async {
      final h = Harness(req: request(within: 60));
      h.controller.start();
      await h.holdFor(const Duration(seconds: 2));
      final epoch = h.controller.windowEpoch;
      h.controller.onNudge(const ArsbNudge(text: 'Sorry?', audioB64: '', retry: true));
      expect(h.controller.windowEpoch, epoch);
      expect(h.controller.window, const Duration(seconds: 60));
    });

    test('a NUDGE while the driver is recording is not spoken over them', () async {
      final h = Harness();
      h.controller.start();
      await h.press();
      expect(h.phase, CheckInPhase.recording);
      final before = h.backend.spoken.length + h.backend.played.length;

      h.controller.onNudge(ArsbNudge(text: 'Everything okay?', audioB64: base64Encode([1])));
      await h.settle();

      expect(h.phase, CheckInPhase.recording);
      expect(h.backend.spoken.length + h.backend.played.length, before);
      expect(h.controller.nudgeText, 'Everything okay?');
    });

    test('a NUDGE before any reply is spoken and shown, and changes nothing else', () async {
      final h = Harness();
      h.controller.start();
      await h.settle();
      h.controller.onNudge(const ArsbNudge(text: 'Everything okay?', audioB64: ''));
      await h.settle();
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.nudgeText, 'Everything okay?');
      expect(h.backend.spoken.map((e) => e.text), contains('Everything okay?'));
      expect(h.closes, isEmpty);
    });
  });

  group('server ERROR frames', () {
    Future<Harness> replied() async {
      final h = Harness();
      h.controller.start();
      await h.holdFor(const Duration(seconds: 2));
      expect(h.phase, CheckInPhase.sent);
      return h;
    }

    test('bad_audio: say so and let them try again', () async {
      final h = await replied();
      h.controller.onServerError(const ArsbServerError(code: ArsbErrorCode.badAudio));
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, contains('recording'));
      expect(h.closes, isEmpty);
    });

    test('rate_limited: asks them to wait', () async {
      final h = await replied();
      h.controller.onServerError(const ArsbServerError(code: ArsbErrorCode.rateLimited));
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, contains('wait'));
    });

    test('voice_consent_required: a message, in any phase', () async {
      final h = Harness();
      h.controller.start();
      await h.press();
      expect(h.phase, CheckInPhase.recording);
      h.controller.onServerError(const ArsbServerError(code: ArsbErrorCode.voiceConsentRequired));
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, contains('turned off'));
    });

    test('no_open_checkin closes it quietly', () async {
      final h = await replied();
      h.controller.onServerError(const ArsbServerError(code: ArsbErrorCode.noOpenCheckin));
      expect(h.closes, [CheckInClose.noLongerOpen]);
    });

    test('an unknown code gets a generic message', () async {
      final h = await replied();
      h.controller.onServerError(const ArsbServerError(code: 'brand_new_code'));
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, contains('Something went wrong'));
    });

    test('an error mid-recording does not interrupt the answer', () async {
      final h = Harness();
      h.controller.start();
      await h.press();
      h.controller.onServerError(const ArsbServerError(code: ArsbErrorCode.badAudio));
      expect(h.phase, CheckInPhase.recording);
    });

    test('an error after the thanks or the end is ignored', () async {
      final h = Harness();
      h.recorder.access = false;
      h.controller.start();
      await h.press();
      h.controller.confirmByTap();
      h.controller.onNudge(const ArsbNudge(text: '', audioB64: ''));
      expect(h.phase, CheckInPhase.confirmed);
      h.controller.onServerError(const ArsbServerError(code: ArsbErrorCode.badAudio));
      expect(h.phase, CheckInPhase.confirmed);
    });
  });

  group('the same check-in sent again', () {
    test('refreshWindow keeps a recording in progress and restarts the clock', () async {
      final h = Harness(req: request(within: 30));
      h.controller.start();
      await h.press();
      final epoch = h.controller.windowEpoch;
      final prompts = h.backend.spoken.length;

      h.controller.refreshWindow(const Duration(seconds: 45));

      expect(h.phase, CheckInPhase.recording);
      expect(h.controller.window, const Duration(seconds: 45));
      expect(h.controller.windowEpoch, epoch + 1);
      expect(h.backend.spoken.length, prompts, reason: 'the prompt is not replayed');
      expect(h.timers.active.map((t) => t.delay), contains(const Duration(seconds: 45)));
      expect(h.recorder.count('cancel'), 0);
    });

    test('is ignored once thanked or closed', () async {
      final h = Harness();
      h.controller.start();
      h.controller.dismiss();
      final epoch = h.controller.windowEpoch;
      h.controller.refreshWindow(const Duration(seconds: 45));
      expect(h.controller.windowEpoch, epoch);
    });
  });

  group('closing', () {
    test('the response window running out closes it and stops everything', () async {
      final h = Harness(req: request(within: 30));
      h.controller.start();
      await h.settle();

      h.timerWith(const Duration(seconds: 30)).fire();

      expect(h.closes, [CheckInClose.expired]);
      expect(h.controller.isClosed, isTrue);
      expect(h.recorder.count('cancel'), 1);
      expect(h.timers.active, isEmpty);
    });

    test('closing mid-recording throws the recording away and sends nothing', () async {
      final h = Harness();
      h.controller.start();
      await h.press();
      expect(h.phase, CheckInPhase.recording);

      h.controller.dismiss();
      await h.settle();

      expect(h.closes, [CheckInClose.dismissed]);
      expect(h.sent, isEmpty);
      expect(h.recorder.count('cancel'), greaterThanOrEqualTo(1));
      expect(h.timers.active, isEmpty);
    });

    test('dismiss is idempotent and later calls are harmless', () async {
      final h = Harness();
      h.controller.start();
      h.controller.dismiss();
      h.controller.dismiss();
      expect(h.closes, hasLength(1));

      await h.controller.pressMic();
      h.controller.onNudge(const ArsbNudge(text: 'late', audioB64: ''));
      h.controller.confirmByTap();
      await h.settle();
      expect(h.recorder.count('start'), 0);
      expect(h.closes, hasLength(1));
    });

    test('a reply that finishes after the overlay closed is not sent', () async {
      final h = Harness();
      h.controller.start();
      await h.press();
      h.controller.dismiss();
      await h.controller.releaseMic();
      await h.settle();
      expect(h.sent, isEmpty);
    });
  });

  group('microphone off', () {
    test('without access the driver is offered Settings or a tap to confirm', () async {
      final h = Harness();
      h.recorder.access = false;
      h.controller.start();
      await h.press();

      expect(h.phase, CheckInPhase.micDenied);
      expect(h.recorder.count('start'), 0, reason: 'never records without access');
      expect(h.sent, isEmpty);
    });

    test('"I\'m OK" sends a CONFIRM, and the server\'s NUDGE is the thanks', () async {
      final h = Harness();
      h.recorder.access = false;
      h.controller.start();
      await h.press();
      expect(h.phase, CheckInPhase.micDenied);

      h.controller.confirmByTap();
      await h.settle();
      expect(h.confirms, 1);
      expect(h.sent, isEmpty, reason: 'no audio, just the confirm');
      expect(h.phase, CheckInPhase.sent);
      expect(h.closes, isEmpty);

      h.controller.onNudge(const ArsbNudge(text: 'Great — thanks.', audioB64: ''));
      await h.settle();
      expect(h.phase, CheckInPhase.confirmed);
      expect(h.controller.nudgeText, 'Great — thanks.');
      h.timerWith(h.controller.confirmedHold).fire();
      expect(h.closes, [CheckInClose.confirmed]);
    });

    test('no NUDGE after a confirm: the thanks still shows after the 8 s window', () async {
      final h = Harness();
      h.recorder.access = false;
      h.controller.start();
      await h.press();
      h.controller.confirmByTap();

      h.timerWith(h.controller.confirmGrace).fire();
      expect(h.phase, CheckInPhase.confirmed, reason: '"Thanks — you\'re all set"');
      expect(h.closes, isEmpty);
      h.timerWith(h.controller.confirmedHold).fire();
      expect(h.closes, [CheckInClose.confirmed]);
    });

    test('mic off and no way to send: closes with a note (as before)', () async {
      final h = Harness(confirmOk: false);
      h.recorder.access = false;
      h.controller.start();
      await h.press();

      h.controller.confirmByTap();
      await h.settle();

      expect(h.closes, [CheckInClose.tapConfirmed]);
      expect(h.sent, isEmpty);
    });

    test('with the mic available, a tap-to-confirm is offered too (noisy car)', () async {
      final h = Harness();
      h.controller.start();
      expect(h.phase, CheckInPhase.prompt);

      h.controller.confirmByTap();
      await h.settle();

      expect(h.confirms, 1);
      expect(h.phase, CheckInPhase.sent);
      expect(h.recorder.count('start'), 0, reason: 'never opened the mic');
      h.controller.onNudge(const ArsbNudge(text: '', audioB64: ''));
      expect(h.phase, CheckInPhase.confirmed);
    });

    test('with the mic available and nothing sendable, the driver is told and can retry', () async {
      final h = Harness(confirmOk: false);
      h.controller.start();
      h.controller.confirmByTap();
      expect(h.phase, CheckInPhase.prompt);
      expect(h.controller.hint, contains('connection'));
      expect(h.closes, isEmpty);

      h.confirmOk = true;
      h.controller.confirmByTap();
      expect(h.phase, CheckInPhase.sent);
    });

    test('a NUDGE after an "I\'m OK" tap is the ack; one after a spoken reply is not', () async {
      final tapped = Harness();
      tapped.controller.start();
      tapped.controller.confirmByTap();
      tapped.controller.onNudge(const ArsbNudge(text: 'Thanks.', audioB64: ''));
      expect(tapped.phase, CheckInPhase.confirmed);

      final spoken = Harness();
      spoken.controller.start();
      await spoken.holdFor(const Duration(seconds: 2));
      spoken.controller.onNudge(const ArsbNudge(text: 'Thanks.', audioB64: ''));
      expect(spoken.phase, CheckInPhase.prompt);
    });

    test('a confirm is ignored while recording, after sending, and once closed', () async {
      final h = Harness();
      h.controller.start();
      await h.press();
      h.controller.confirmByTap();
      expect(h.confirms, 0, reason: 'mid-recording');

      h.clock.advance(const Duration(seconds: 2));
      await h.controller.releaseMic();
      await h.settle();
      h.controller.confirmByTap();
      expect(h.confirms, 0, reason: 'already replied');

      final h2 = Harness();
      h2.controller.start();
      h2.controller.dismiss();
      h2.controller.confirmByTap();
      expect(h2.confirms, 0);
    });

    test('Settings opens the OS page', () async {
      final h = Harness();
      await h.controller.openMicSettings();
      expect(h.recorder.log, ['settings']);
    });

    test('after turning the mic on in Settings the next press records', () async {
      final h = Harness();
      h.recorder.access = false;
      h.controller.start();
      await h.press();
      expect(h.phase, CheckInPhase.micDenied);

      h.recorder.access = true;
      await h.holdFor(const Duration(seconds: 2));
      expect(h.sent, hasLength(1));
    });
  });
}
