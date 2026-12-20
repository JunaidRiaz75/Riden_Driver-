import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riden_driver_app/Config/arsb_remote_flags.dart';

/// Switches for driver-app features that ship dark.
///
/// Every flag defaults to OFF: with the defaults the app behaves exactly as it
/// did before the feature was added. To turn one on for a build:
///
///     flutter run --dart-define=ARSB_VOICE_CHECKIN=true
///
/// The values are plain static fields so a test can flip one and put it back
/// with [resetForTests]. The three ARSB ones ([arsbVoiceCheckin],
/// [driveReport], [arsbCardQueue]) are getters instead: the build-time value
/// (or a test's override) OR the server's client flag ([ArsbRemoteFlags]), so
/// ops can switch them on without a store build. The server can never turn
/// off a feature the build switched on.
class FeatureFlags {
  const FeatureFlags._();

  static const bool _arsbVoiceCheckinDefault =
      bool.fromEnvironment('ARSB_VOICE_CHECKIN', defaultValue: false);
  static const bool _driveReportDefault =
      bool.fromEnvironment('DRIVE_REPORT', defaultValue: false);
  static const bool _tipCelebrationDefault =
      bool.fromEnvironment('TIP_CELEBRATION', defaultValue: false);
  static const bool _arsbCardQueueDefault =
      bool.fromEnvironment('P1_CARD_QUEUE', defaultValue: false);
  static const bool _offlineActionQueueDefault =
      bool.fromEnvironment('P1_OFFLINE_QUEUE', defaultValue: false);
  static const bool _autoArriveDefault =
      bool.fromEnvironment('P1_AUTO_ARRIVE', defaultValue: false);
  static const bool _atDestinationPromptDefault =
      bool.fromEnvironment('P1_AT_DESTINATION', defaultValue: false);
  static const bool _tripCompleteCountUpDefault =
      bool.fromEnvironment('P1_TRIP_COMPLETE', defaultValue: false);
  static const bool _todayTickerDefault =
      bool.fromEnvironment('P1_TODAY_TICKER', defaultValue: false);

  /// ARSB voice safety check-ins: the voice-consent prompt after Home, the
  /// Settings switch, the `/ws/checkin` channel, the check-in sheet, the
  /// geofence / coaching / nudge banners and the audio-session changes that
  /// come with them. Needs the API consent endpoints and ARSB M-02 live.
  ///
  /// Server: `arsb_voice_checkin_enabled`. The driver's consent is still
  /// required before the channel opens.
  static bool get arsbVoiceCheckin =>
      _arsbVoiceCheckin || ArsbRemoteFlags.I.voiceCheckin;
  static set arsbVoiceCheckin(bool on) => _arsbVoiceCheckin = on;
  static bool _arsbVoiceCheckin = _arsbVoiceCheckinDefault;

  /// The post-drive report: polling after a ride ends, the "report ready"
  /// banner and the "Drive report" row on a completed trip. Needs
  /// `GET /rides/{id}/drive-report` on the API.
  /// Server: `drive_report_enabled`.
  static bool get driveReport => _driveReport || ArsbRemoteFlags.I.driveReport;
  static set driveReport(bool on) => _driveReport = on;
  static bool _driveReport = _driveReportDefault;

  /// The full-screen "You got a tip!" celebration for the `tip_received` push.
  /// Off keeps the snackbar the app has always shown.
  static bool tipCelebration = _tipCelebrationDefault;

  // ---- Phase 1 trip-lifecycle UI (design preview screens 04-08) ----------

  /// P1_CARD_QUEUE. The one-at-a-time ARSB card queue (priority: anomaly >
  /// ride request > trip prompt > next ride > Thrust alert > shift brief) and,
  /// with it, ride requests entering that queue. The request card itself is
  /// unchanged. Off: a ride request shows exactly as before.
  /// Server: `arsb_card_queue_enabled`.
  static bool get arsbCardQueue =>
      _arsbCardQueue || ArsbRemoteFlags.I.cardQueue;
  static set arsbCardQueue(bool on) => _arsbCardQueue = on;
  static bool _arsbCardQueue = _arsbCardQueueDefault;

  /// P1_OFFLINE_QUEUE. The "Connection lost" banner and the queue that saves
  /// Arrive / Start / Complete taps and location posts while offline and
  /// replays them in order on reconnect. Off: the taps fail as they always did.
  static bool offlineActionQueue = _offlineActionQueueDefault;

  /// P1_AUTO_ARRIVE. Marks the driver arrived by itself within 40 m of the
  /// pickup on a steady, accurate GPS fix (`POST .../arrived {source: auto}`,
  /// API #269). Off: Arrive stays a manual tap.
  static bool autoArrive = _autoArriveDefault;

  /// P1_AT_DESTINATION. The "At destination?" one-tap Complete card (reads
  /// `near_destination` from `GET .../live`, else a local 60 m check). Never
  /// completes by itself. Off: Drop Off Complete stays the only way.
  static bool atDestinationPrompt = _atDestinationPromptDefault;

  /// P1_TRIP_COMPLETE. The "Trip complete" earnings count-up after Complete.
  /// Off: the rating sheet follows Complete directly, as before.
  static bool tripCompleteCountUp = _tripCompleteCountUpDefault;

  /// P1_TODAY_TICKER. The online map's earnings pill becomes the "TODAY"
  /// ticker (live dot, DM Mono, counts up when a trip pays).
  static bool todayTicker = _todayTickerDefault;

  /// Puts every flag back to its build-time value and forgets the server's
  /// answer (the tests' tearDown).
  @visibleForTesting
  static void resetForTests() {
    ArsbRemoteFlags.I.resetForTests();
    arsbVoiceCheckin = _arsbVoiceCheckinDefault;
    driveReport = _driveReportDefault;
    tipCelebration = _tipCelebrationDefault;
    arsbCardQueue = _arsbCardQueueDefault;
    offlineActionQueue = _offlineActionQueueDefault;
    autoArrive = _autoArriveDefault;
    atDestinationPrompt = _atDestinationPromptDefault;
    tripCompleteCountUp = _tripCompleteCountUpDefault;
    todayTicker = _todayTickerDefault;
  }
}
