import 'package:flutter/foundation.dart';

/// The server's half of the ARSB switches, from GET /config/client-flags:
///
///  * `arsb_voice_checkin_enabled` -> [voiceCheckin]
///  * `arsb_card_queue_enabled`    -> [cardQueue]
///  * `drive_report_enabled`       -> [driveReport]
///  * `arsb_ui_liveness_enabled`   -> [livenessFeedback]
///  * `arsb_ui_ai_status_enabled`  -> [aiStatusIndicator]
///
/// A missing key (an older API) is off. The server can only turn a feature ON:
/// FeatureFlags / ArsbUiFlags read `build-time value || server value`, so a
/// build compiled with a flag on keeps it on whatever the server says.
///
/// Notifies when any value changes, so the screens and services that attach
/// once (the overlay host, the cards feed, the voice-consent offer, the
/// Settings row) can follow a flag that arrives late or is switched off.
class ArsbRemoteFlags extends ChangeNotifier {
  ArsbRemoteFlags._();
  static final ArsbRemoteFlags I = ArsbRemoteFlags._();

  bool _voiceCheckin = false;
  bool _cardQueue = false;
  bool _driveReport = false;
  bool _livenessFeedback = false;
  bool _aiStatusIndicator = false;

  bool get voiceCheckin => _voiceCheckin;
  bool get cardQueue => _cardQueue;
  bool get driveReport => _driveReport;
  bool get livenessFeedback => _livenessFeedback;
  bool get aiStatusIndicator => _aiStatusIndicator;

  /// Takes a fresh server answer. Notifies only when something changed.
  void apply({
    required bool voiceCheckin,
    required bool cardQueue,
    required bool driveReport,
    required bool livenessFeedback,
    required bool aiStatusIndicator,
  }) {
    if (voiceCheckin == _voiceCheckin &&
        cardQueue == _cardQueue &&
        driveReport == _driveReport &&
        livenessFeedback == _livenessFeedback &&
        aiStatusIndicator == _aiStatusIndicator) {
      return;
    }
    _voiceCheckin = voiceCheckin;
    _cardQueue = cardQueue;
    _driveReport = driveReport;
    _livenessFeedback = livenessFeedback;
    _aiStatusIndicator = aiStatusIndicator;
    notifyListeners();
  }

  /// Everything back to off (no notification; listeners stay registered).
  /// For tests: FeatureFlags.resetForTests / ArsbUiFlags.resetForTests call it.
  void resetForTests() {
    _voiceCheckin = false;
    _cardQueue = false;
    _driveReport = false;
    _livenessFeedback = false;
    _aiStatusIndicator = false;
  }
}
