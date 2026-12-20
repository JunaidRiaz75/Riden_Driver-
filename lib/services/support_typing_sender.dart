import 'dart:async';

/// Tells support the driver is typing (POST /support/messages/typing), so the
/// support assistant waits for them to finish instead of answering
/// mid-thought, and staff see "typing…".
///
/// While the draft keeps changing, `typing: true` goes out at most once every
/// [resendEvery] (the server treats an indicator older than 12 s as stopped).
/// After [idleAfter] without a keystroke, or when the draft is emptied,
/// `typing: false` goes out once. Sending a message ends typing on the server,
/// so [onSent] just resets. Never throws: [send] failures are the caller's.
class SupportTypingSender {
  SupportTypingSender(
    this.send, {
    this.resendEvery = const Duration(seconds: 4),
    this.idleAfter = const Duration(seconds: 3),
  });

  final Future<void> Function(bool isTyping) send;
  final Duration resendEvery;
  final Duration idleAfter;

  bool _active = false;
  bool _resendDue = true;
  Timer? _resend;
  Timer? _idle;

  bool get active => _active;

  void onDraftChanged(String text) {
    if (text.trim().isEmpty) {
      stop();
      return;
    }
    if (!_active || _resendDue) {
      _active = true;
      _resendDue = false;
      _resend?.cancel();
      _resend = Timer(resendEvery, () => _resendDue = true);
      unawaited(send(true));
    }
    _idle?.cancel();
    _idle = Timer(idleAfter, stop);
  }

  /// The draft went quiet or empty: one "stopped".
  void stop() {
    _idle?.cancel();
    _idle = null;
    if (!_active) return;
    _reset();
    unawaited(send(false));
  }

  /// The message was sent: the server already cleared typing.
  void onSent() {
    _idle?.cancel();
    _idle = null;
    _reset();
  }

  void _reset() {
    _active = false;
    _resendDue = true;
    _resend?.cancel();
    _resend = null;
  }

  void dispose() => stop();
}
