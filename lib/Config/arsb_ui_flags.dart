import 'package:flutter/foundation.dart' show kDebugMode, kProfileMode, visibleForTesting;
import 'package:riden_driver_app/Config/arsb_remote_flags.dart';

/// Switches for the driver app's ARSB UI layer (Phase I). Every one defaults
/// to OFF: with the defaults nothing from this layer is in the widget tree and
/// it makes no network call, so the app behaves exactly as before. The one
/// exception is [deadheadShield] (ON): its server answers `shown: false` while
/// the skill is off or in shadow, so the server is the real switch.
///
/// To turn one on for a build:
///
///     flutter run --dart-define=ARSB_UI_AI_STATUS=true
///
/// The values are plain static fields so a test can flip one and put it back
/// with [resetForTests]. [aiStatusIndicator] and [livenessFeedback] are
/// getters instead: the build-time value (or a test's override) OR the
/// server's client flag ([ArsbRemoteFlags]), so ops can switch them on without
/// a store build. The server can never turn off what the build switched on.
///
/// Same pattern as the driver app's other dark-shipped features. (The unmerged
/// `split/*` branches carry a `FeatureFlags` class in `feature_flags.dart`;
/// this file is deliberately separate so the two merge without a conflict.)
class ArsbUiFlags {
  const ArsbUiFlags._();

  static const bool _aiStatusDefault =
      bool.fromEnvironment('ARSB_UI_AI_STATUS', defaultValue: false);
  static const bool _livenessDefault =
      bool.fromEnvironment('ARSB_UI_LIVENESS', defaultValue: false);
  static const bool _docExpiryBannerDefault =
      bool.fromEnvironment('ARSB_UI_DOC_EXPIRY_BANNER', defaultValue: false);
  static const bool _riskChallengeDefault =
      bool.fromEnvironment('ARSB_UI_RISK_CHALLENGE', defaultValue: false);
  static const bool _earningsForecastRowDefault = bool.fromEnvironment(
    'ARSB_UI_EARNINGS_FORECAST_ROW',
    defaultValue: false,
  );
  static const bool _matchingHintsDefault =
      bool.fromEnvironment('ARSB_UI_MATCHING_HINTS', defaultValue: false);
  static const bool _deadheadShieldDefault =
      bool.fromEnvironment('ARSB_UI_DEADHEAD_SHIELD', defaultValue: true);

  /// D-1: the "AI Active" / "Manual Mode" pill in the online header.
  /// Reads the driver-readable `GET /status/ai`; any error or 4xx resolves to
  /// "unknown" and shows nothing, by design.
  /// Server: `arsb_ui_ai_status_enabled`.
  static bool get aiStatusIndicator =>
      _aiStatusIndicator || ArsbRemoteFlags.I.aiStatusIndicator;
  static set aiStatusIndicator(bool on) => _aiStatusIndicator = on;
  static bool _aiStatusIndicator = _aiStatusDefault;

  /// D-2: voice check-in liveness feedback (verified tick, retry sheet, fail
  /// sheet). Driven by the M-02 `LIVENESS` frame (`liveness` +
  /// `liveness_reason`) on the check-in socket.
  /// Server: `arsb_ui_liveness_enabled`.
  static bool get livenessFeedback =>
      _livenessFeedback || ArsbRemoteFlags.I.livenessFeedback;
  static set livenessFeedback(bool on) => _livenessFeedback = on;
  static bool _livenessFeedback = _livenessDefault;

  /// D-3: the expiring-document banners at the top of Home. The data comes
  /// from the document checklist endpoints that already exist.
  static bool documentExpiryBanner = _docExpiryBannerDefault;

  /// D-4: the booking-offer risk interstitial (challenge) and the flag dot.
  /// Needs the offer payload to carry `risk_action` / `risk_reason` and a
  /// verification endpoint.
  static bool riskChallenge = _riskChallengeDefault;

  /// D-5: the "Forecast this week" row in the earnings summary. The data comes
  /// from `GET /drivers/me/earnings-forecast`, which already exists.
  static bool earningsForecastRow = _earningsForecastRowDefault;

  /// D-6: the matching-hints cards on the waiting screen. Needs
  /// `GET /drivers/me/matching-hints`.
  static bool matchingHints = _matchingHintsDefault;

  /// The "long drive back" strip on a ride offer and the "Plan your way
  /// back" card on the trip (`GET /ai/skills/deadhead-shield/advice`).
  /// Defaults ON, unlike the rest: the server answers `shown: false` while
  /// the skill is off or in shadow, so it is the real switch; this is the
  /// client-side kill switch (`--dart-define=ARSB_UI_DEADHEAD_SHIELD=false`
  /// builds without it: no request, nothing on screen).
  static bool deadheadShield = _deadheadShieldDefault;

  /// The design gallery (`lib/dev/arsb_gallery_main.dart`) is for debug and
  /// profile builds only; it can never be reached from a release build.
  static bool get galleryAvailable => kDebugMode || kProfileMode;

  /// Puts every flag back to its build-time value and forgets the server's
  /// answer (a test's tearDown).
  @visibleForTesting
  static void resetForTests() {
    ArsbRemoteFlags.I.resetForTests();
    aiStatusIndicator = _aiStatusDefault;
    livenessFeedback = _livenessDefault;
    documentExpiryBanner = _docExpiryBannerDefault;
    riskChallenge = _riskChallengeDefault;
    earningsForecastRow = _earningsForecastRowDefault;
    matchingHints = _matchingHintsDefault;
    deadheadShield = _deadheadShieldDefault;
  }
}
