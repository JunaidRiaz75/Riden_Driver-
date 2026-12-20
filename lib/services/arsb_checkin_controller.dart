import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/models/liveness_result.dart';
import 'package:riden_driver_app/services/arsb_voice_player.dart';
import 'package:riden_driver_app/services/arsb_voice_recorder.dart';
import 'package:riden_driver_app/utils/timer_factory.dart';

/// Where one safety check-in stands, for the overlay to draw.
enum CheckInPhase {
  /// The prompt is on screen; waiting for the driver to hold the mic. Also
  /// where a spoken reply the server did not accept lands again (with the
  /// server's words under the button).
  prompt,

  /// The mic is open (button held, 5 s at most).
  recording,

  /// A reply (spoken, or the in-app "I'm OK" tap) went up the socket. For a
  /// spoken reply the server stays SILENT when the word was right, so the
  /// sheet keeps waiting — a NUDGE means "try again".
  sent,

  /// The server acknowledged an "I'm OK" tap: "Thanks — you're all set".
  confirmed,

  /// The response window ran out after a reply with no objection from the
  /// server: a neutral "Check-in ended" (not a green thanks).
  ended,

  /// The microphone is off for Riden; the driver can open Settings or tap to
  /// confirm they are OK instead.
  micDenied,
}

/// Why the overlay closed.
enum CheckInClose {
  /// `respond_within_s` ran out with no reply.
  expired,

  /// The window ran out after a spoken reply the server did not object to.
  ended,

  /// The server acknowledged an "I'm OK" tap.
  confirmed,

  /// The driver tapped "I'm OK" but no confirm could be sent (no open socket):
  /// closed with a note instead.
  tapConfirmed,

  /// The server says no check-in is waiting any more.
  noLongerOpen,

  /// The ride ended, consent was withdrawn, or a different check-in replaced
  /// this one.
  dismissed,
}

/// One safety check-in, start to finish.
///
/// Flow: CHECK_IN_REQUEST arrives -> the prompt is played (server audio, or the
/// phone's voice) and the challenge word shown -> the driver holds the mic and
/// says it (5 s cap) -> the WAV goes up the socket.
///
/// What the server does next decides the screen:
///  * **Silence** — the word was right. The sheet keeps waiting and only closes
///    when `respond_within_s` has fully elapsed ("Check-in ended", neutral).
///  * **NUDGE** — something is wrong ("Sorry, I didn't catch that", a missing
///    word, a replay, a contextual nudge). The sheet returns to the prompt with
///    the mic enabled and the server's words shown and spoken.
///  * **ERROR** — a short message (`bad_audio`, `rate_limited`,
///    `voice_consent_required`); `no_open_checkin` closes it quietly.
///
/// The one acknowledgement is for the in-app "I'm OK" tap: the server answers a
/// CONFIRM with a NUDGE, which shows "Thanks — you're all set".
///
/// Pure logic over injected recorder / player / socket-send / timers, so every
/// rule below is covered by unit tests.
class ArsbCheckInController extends ChangeNotifier {
  ArsbCheckInController({
    required this.request,
    required ArsbRecorder recorder,
    required ArsbVoicePlayer player,
    required bool Function(Uint8List wav) sendAudio,
    bool Function()? sendConfirm,
    required TimerFactory timer,
    required void Function(CheckInClose reason) onClose,
    DateTime Function()? now,
    this.language,
    this.maxRecording = const Duration(seconds: 5),
    this.minRecording = const Duration(milliseconds: 600),
    this.confirmGrace = const Duration(seconds: 8),
    this.confirmedHold = const Duration(seconds: 4),
    this.endedHold = const Duration(seconds: 3),
    this.retryWindow = const Duration(seconds: 15),
  })  : _recorder = recorder,
        _player = player,
        _sendAudio = sendAudio,
        _sendConfirm = sendConfirm ?? (() => false),
        _timer = timer,
        _onClose = onClose,
        _now = now ?? DateTime.now;

  final ArsbCheckInRequest request;
  final ArsbRecorder _recorder;
  final ArsbVoicePlayer _player;
  final bool Function(Uint8List wav) _sendAudio;
  final bool Function() _sendConfirm;
  final TimerFactory _timer;
  final void Function(CheckInClose reason) _onClose;
  final DateTime Function() _now;

  /// BCP-47 voice for the phone's own text-to-speech (`en-CA` / `fr-CA`).
  final String? language;

  /// The reply is cut off here even if the button is still held.
  final Duration maxRecording;

  /// A reply shorter than this was an accidental tap, not an answer.
  final Duration minRecording;

  /// After an "I'm OK" tap, how long to wait for the server's acknowledging
  /// NUDGE before showing the thanks anyway.
  final Duration confirmGrace;

  /// How long "Thanks — you're all set" stays up.
  final Duration confirmedHold;

  /// How long the neutral "Check-in ended" stays up.
  final Duration endedHold;

  /// When the server asks the driver to try again, they get at least this long
  /// (escalation is still the server's decision).
  final Duration retryWindow;

  CheckInPhase _phase = CheckInPhase.prompt;
  CheckInPhase get phase => _phase;

  /// A one-line message under the button ("Hold the button while you speak").
  String? hint;

  /// What the server's nudge said, to show under the thanks.
  String? nudgeText;

  bool get isClosed => _closed;

  bool _closed = false;
  bool _micHeld = false;
  bool _finishing = false;

  /// The reply is an explicit "I'm OK" tap rather than a spoken answer.
  bool _confirmedByTap = false;
  DateTime? _recordingStartedAt;

  /// The current response window and when it began (for the countdown and for
  /// "at least this long" extensions).
  late Duration _window = request.respondWithin;
  late DateTime _windowStartedAt = _now();

  /// Bumped whenever the window is re-armed, so the sheet restarts its bar.
  int windowEpoch = 0;
  Duration get window => _window;
  Timer? _expiry;
  Timer? _cap;
  Timer? _grace;
  Timer? _hold;

  /// Starts the response window and plays the prompt.
  void start() {
    _armWindow(request.respondWithin);
    unawaited(_player.say(
      text: request.text,
      audioB64: request.audioB64,
      mime: request.audioMime,
      language: language,
    ));
  }

  /// The driver put a finger on the mic.
  Future<void> pressMic() async {
    if (_closed || _micHeld) return;
    if (_phase != CheckInPhase.prompt && _phase != CheckInPhase.micDenied) return;
    _micHeld = true;
    hint = null;

    final granted = await _recorder.ensureAccess();
    if (_closed) return;
    if (!granted) {
      _micHeld = false;
      _setPhase(CheckInPhase.micDenied);
      return;
    }
    if (!_micHeld) {
      // The OS permission dialog took the touch (first ever press). Access is
      // granted now; ask for the press again rather than guessing.
      hint = 'Microphone ready. Hold the button and say the word.';
      _setPhase(CheckInPhase.prompt);
      return;
    }
    // Never record our own prompt.
    await _player.stop();
    if (_closed) return;
    try {
      await _recorder.start();
    } catch (_) {
      _micHeld = false;
      hint = 'Couldn\'t start the microphone. Try again.';
      _setPhase(CheckInPhase.prompt);
      return;
    }
    if (_closed) {
      await _recorder.cancel();
      return;
    }
    if (!_micHeld) {
      // Released before the recorder finished opening: that was a tap.
      await _recorder.cancel();
      hint = 'Hold the button while you speak.';
      _setPhase(CheckInPhase.prompt);
      return;
    }
    _recordingStartedAt = _now();
    _setPhase(CheckInPhase.recording);
    _cap = _timer(maxRecording, () => unawaited(_finishRecording()));
  }

  /// The driver lifted their finger.
  Future<void> releaseMic() async {
    _micHeld = false;
    if (_phase == CheckInPhase.recording) await _finishRecording();
  }

  Future<void> _finishRecording() async {
    // A release and the 5 s cap can land together; only the first one counts.
    if (_phase != CheckInPhase.recording || _finishing) return;
    _finishing = true;
    _cap?.cancel();
    _cap = null;
    _micHeld = false;
    final heldFor = _now().difference(_recordingStartedAt ?? _now());
    final wav = await _recorder.stop();
    _finishing = false;
    if (_closed) return;

    if (wav == null || heldFor < minRecording) {
      hint = 'Hold the button while you speak.';
      _setPhase(CheckInPhase.prompt);
      return;
    }
    if (!_sendAudio(wav)) {
      hint = 'Couldn\'t send your reply. Check your connection and try again.';
      _setPhase(CheckInPhase.prompt);
      return;
    }
    hint = null;
    nudgeText = null;
    _confirmedByTap = false;
    // No timer here: a correct reply gets no answer. The window itself ends it.
    _setPhase(CheckInPhase.sent);
  }

  /// The server's NUDGE arrived.
  ///
  /// After an "I'm OK" tap it is the acknowledgement. After a spoken reply it
  /// is an objection — the reply was not accepted — so the sheet goes back to
  /// the prompt (mic enabled) with the server's words shown and spoken. At any
  /// other time it is just something to hear and read.
  void onNudge(ArsbNudge nudge) {
    if (_closed) return;
    final acknowledgesConfirm = _confirmedByTap && _phase == CheckInPhase.sent;
    // Never talk over the driver while they are recording.
    if (!nudge.isEmpty && _phase != CheckInPhase.recording) {
      unawaited(_player.say(
        text: nudge.text,
        audioB64: nudge.audioB64,
        mime: nudge.audioMime,
        language: language,
      ));
    }

    if (acknowledgesConfirm) {
      _grace?.cancel();
      _grace = null;
      nudgeText = nudge.text.isEmpty ? null : nudge.text;
      _setPhase(CheckInPhase.confirmed);
      _hold = _timer(confirmedHold, () => _close(CheckInClose.confirmed));
      return;
    }

    if (nudge.text.isNotEmpty) nudgeText = nudge.text;
    if (_phase == CheckInPhase.sent) {
      // The reply was not accepted: try again.
      _confirmedByTap = false;
      hint = nudge.text.isEmpty && nudge.audioB64.isEmpty ? 'Please say the word again.' : null;
      _ensureWindowAtLeast(retryWindow);
      _setPhase(CheckInPhase.prompt);
    } else {
      notifyListeners();
    }
  }

  /// The server's voice-liveness verdict for the reply just sent (M-02 LIVENESS
  /// frame, only while it enforces liveness).
  ///
  /// `pass` changes nothing here. `retry` / `fail` mean the recording was NOT
  /// accepted as a check-in (the server keeps the check-in open), so, like a
  /// NUDGE objection, the sheet goes back to the prompt with the mic enabled and
  /// the driver gets at least [retryWindow] to try again. What the driver is
  /// told (verified tick, retry sheet, escalation) is drawn by the liveness
  /// feedback host around the sheet.
  void onLiveness(LivenessVerdict verdict) {
    if (_closed || verdict == LivenessVerdict.pass) return;
    if (_phase != CheckInPhase.sent) return;
    _confirmedByTap = false;
    _grace?.cancel();
    _grace = null;
    hint = null;
    _ensureWindowAtLeast(retryWindow);
    _setPhase(CheckInPhase.prompt);
  }

  /// The server answered the app with an ERROR frame.
  void onServerError(ArsbServerError error) {
    if (_closed) return;
    switch (error.code) {
      case ArsbErrorCode.noOpenCheckin:
        // It already ended on the server; nothing left to answer.
        _close(CheckInClose.noLongerOpen);
        return;
      case ArsbErrorCode.voiceConsentRequired:
        _failBack('Voice check-ins are turned off for your account.', always: true);
        return;
      case ArsbErrorCode.badAudio:
        _failBack('We couldn\'t use that recording. Please try again.');
        return;
      case ArsbErrorCode.rateLimited:
        _failBack('Please wait a moment, then try again.');
        return;
      default:
        _failBack('Something went wrong. Please try again.');
    }
  }

  /// An error after a reply returns the sheet to the prompt with [message]. An
  /// error during a recording is left alone (the driver is mid-answer) unless
  /// [always].
  void _failBack(String message, {bool always = false}) {
    if (_phase == CheckInPhase.recording && !always) return;
    if (_phase == CheckInPhase.confirmed || _phase == CheckInPhase.ended) return;
    _confirmedByTap = false;
    _grace?.cancel();
    _grace = null;
    hint = message;
    _setPhase(CheckInPhase.prompt);
  }

  /// The same check-in was sent again (the server re-sends on reconnect): keep
  /// everything as it is — the prompt, a recording in progress — and only
  /// restart the clock.
  void refreshWindow(Duration remaining) {
    if (_closed) return;
    if (_phase == CheckInPhase.confirmed || _phase == CheckInPhase.ended) return;
    _armWindow(remaining);
    notifyListeners();
  }

  /// The driver taps "I'm OK" instead of speaking — the way out when the mic is
  /// off, and an option when a noisy car makes speaking hard. Sends
  /// `{"type":"CONFIRM"}` on the verified socket; the server answers with a
  /// NUDGE (-> "Thanks — you're all set"). With no NUDGE within [confirmGrace]
  /// the thanks is shown anyway. If nothing could be sent: with the mic off the
  /// overlay closes with a note (as before); otherwise the driver is told and
  /// can try again.
  void confirmByTap() {
    if (_closed) return;
    if (_phase != CheckInPhase.prompt && _phase != CheckInPhase.micDenied) return;
    if (!_sendConfirm()) {
      if (_phase == CheckInPhase.micDenied) {
        _close(CheckInClose.tapConfirmed);
      } else {
        hint = 'Couldn\'t send that. Check your connection and try again.';
        _setPhase(CheckInPhase.prompt);
      }
      return;
    }
    _confirmedByTap = true;
    hint = null;
    _setPhase(CheckInPhase.sent);
    _grace = _timer(confirmGrace, _onConfirmGraceElapsed);
  }

  void _onConfirmGraceElapsed() {
    if (_closed) return;
    if (_confirmedByTap && _phase == CheckInPhase.sent) {
      // The driver did confirm and the server sent no NUDGE: still thank them.
      _setPhase(CheckInPhase.confirmed);
      _hold = _timer(confirmedHold, () => _close(CheckInClose.confirmed));
    }
  }

  // ── the response window ──────────────────────────────────────────────────

  void _armWindow(Duration d) {
    _expiry?.cancel();
    _window = d;
    _windowStartedAt = _now();
    windowEpoch++;
    _expiry = _timer(d, _onWindowElapsed);
  }

  void _ensureWindowAtLeast(Duration minimum) {
    final remaining = _window - _now().difference(_windowStartedAt);
    if (remaining < minimum) _armWindow(minimum);
  }

  void _onWindowElapsed() {
    if (_closed) return;
    switch (_phase) {
      case CheckInPhase.sent:
        // A reply went up and the server never objected. Silence after the
        // whole window means it was accepted — say so neutrally, not with a
        // green check.
        _grace?.cancel();
        _setPhase(CheckInPhase.ended);
        _hold = _timer(endedHold, () => _close(CheckInClose.ended));
      case CheckInPhase.confirmed:
        _close(CheckInClose.confirmed);
      case CheckInPhase.ended:
        _close(CheckInClose.ended);
      case CheckInPhase.prompt:
      case CheckInPhase.recording:
      case CheckInPhase.micDenied:
        _close(CheckInClose.expired);
    }
  }

  Future<void> openMicSettings() => _recorder.openSettings();

  /// Closes the check-in from outside (the ride ended, or a newer check-in
  /// arrived).
  void dismiss() => _close(CheckInClose.dismissed);

  void _setPhase(CheckInPhase next) {
    _phase = next;
    notifyListeners();
  }

  void _close(CheckInClose reason) {
    if (_closed) return;
    _closed = true;
    _micHeld = false;
    _expiry?.cancel();
    _cap?.cancel();
    _grace?.cancel();
    _hold?.cancel();
    unawaited(_recorder.cancel());
    unawaited(_player.stop());
    _onClose(reason);
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _expiry?.cancel();
    _cap?.cancel();
    _grace?.cancel();
    _hold?.cancel();
    super.dispose();
  }
}
