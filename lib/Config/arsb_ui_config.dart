/// Limits and timings of the ARSB UI layer, in one place so no widget or
/// controller carries a magic number. (None of these are money or policy
/// values; they are presentation limits taken from the design brief.)
class ArsbUiConfig {
  const ArsbUiConfig._();

  // ── D-1 AI status ──────────────────────────────────────────────────
  /// How long a read of the AI-supervision status is reused.
  static const Duration aiStatusCacheTtl = Duration(minutes: 5);

  // ── D-2 liveness ───────────────────────────────────────────────────
  /// Recording attempts before a voice check-in is escalated.
  static const int livenessMaxAttempts = 3;

  /// "Voice verified" stays this long before the flow continues.
  static const Duration livenessVerifiedHold = Duration(milliseconds: 1500);

  // ── D-3 document banners ───────────────────────────────────────────
  /// How often the document status is re-read.
  static const Duration documentStatusInterval = Duration(hours: 24);

  /// A dismissed (amber) banner comes back after this long.
  static const Duration documentDismissFor = Duration(hours: 24);

  /// Banners stacked at once (most urgent first).
  static const int documentBannerMax = 2;

  // ── D-4 risk challenge ─────────────────────────────────────────────
  static const int riskCodeLength = 4;
  static const int riskMaxAttempts = 3;
  static const int riskCountdownSeconds = 30;

  /// The brief's "Time's up" message is visible this long before the offer
  /// is declined.
  static const Duration riskTimeUpHold = Duration(milliseconds: 1500);

  // ── D-6 matching hints ─────────────────────────────────────────────
  static const Duration matchingHintsInterval = Duration(minutes: 3);
  static const int matchingHintsMax = 3;
}
