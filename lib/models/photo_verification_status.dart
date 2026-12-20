/// Driver photo verification (Phase K Item 3): what
/// GET /drivers/me/photo-verification says.
///
/// At go-online the server may ask for a live selfie; a person in the ops
/// console compares it with the profile photo. Until they approve it the
/// driver can't go online. The app never decides anything here — it shows
/// the server's state and sends the selfie.
enum PhotoVerificationState { clear, selfieRequired, pendingReview, suspended }

PhotoVerificationState _stateOf(Object? raw) => switch (raw?.toString()) {
  'selfie_required' => PhotoVerificationState.selfieRequired,
  'pending_review' => PhotoVerificationState.pendingReview,
  'suspended' => PhotoVerificationState.suspended,
  _ => PhotoVerificationState.clear,
};

DateTime? _time(Object? raw) {
  final s = raw?.toString() ?? '';
  if (s.isEmpty) return null;
  return DateTime.tryParse(s)?.toUtc();
}

int _int(Object? raw, int fallback) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString() ?? '') ?? fallback;
}

/// One check: the open one, else the latest.
class PhotoVerificationCheck {
  const PhotoVerificationCheck({
    required this.id,
    required this.status,
    this.challengedAt,
    this.expiresAt,
    this.submittedAt,
    this.reviewedAt,
    this.decisionReason,
  });

  final String id;

  /// challenged | submitted | approved | rejected | expired
  final String status;
  final DateTime? challengedAt;
  final DateTime? expiresAt;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;

  /// Only filled for a rejection.
  final String? decisionReason;

  bool get isChallenged => status == 'challenged';
  bool get isRejected => status == 'rejected';

  static PhotoVerificationCheck? parse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final reason = raw['decision_reason']?.toString().trim() ?? '';
    return PhotoVerificationCheck(
      id: id,
      status: raw['status']?.toString() ?? '',
      challengedAt: _time(raw['challenged_at']),
      expiresAt: _time(raw['expires_at']),
      submittedAt: _time(raw['submitted_at']),
      reviewedAt: _time(raw['reviewed_at']),
      decisionReason: reason.isEmpty ? null : reason,
    );
  }
}

class PhotoVerificationStatus {
  const PhotoVerificationStatus({
    required this.enabled,
    required this.state,
    this.suspended = false,
    this.suspendedReason,
    this.lastVerifiedAt,
    this.failures = 0,
    this.maxFailures = 2,
    this.timeoutMinutes = 5,
    this.verification,
  });

  /// False while the market's flag is off: nothing to show.
  final bool enabled;
  final PhotoVerificationState state;
  final bool suspended;

  /// `timeout` | `rejected` (or null).
  final String? suspendedReason;
  final DateTime? lastVerifiedAt;
  final int failures;
  final int maxFailures;
  final int timeoutMinutes;
  final PhotoVerificationCheck? verification;

  factory PhotoVerificationStatus.parse(Object? raw) {
    final m = raw is Map ? raw : const {};
    final reason = m['suspended_reason']?.toString().trim() ?? '';
    return PhotoVerificationStatus(
      enabled: m['enabled'] == true,
      state: _stateOf(m['state']),
      suspended: m['suspended'] == true,
      suspendedReason: reason.isEmpty ? null : reason,
      lastVerifiedAt: _time(m['last_verified_at']),
      failures: _int(m['failures'], 0),
      maxFailures: _int(m['max_failures'], 2),
      timeoutMinutes: _int(m['timeout_minutes'], 5),
      verification: PhotoVerificationCheck.parse(m['verification']),
    );
  }

  /// The open check waiting for a selfie, if any.
  PhotoVerificationCheck? get openCheck =>
      state == PhotoVerificationState.selfieRequired &&
          (verification?.isChallenged ?? false)
      ? verification
      : null;

  /// Clear, but the latest check was rejected: a new selfie is asked for at
  /// the next go-online.
  bool get lastRejected =>
      state == PhotoVerificationState.clear &&
      (verification?.isRejected ?? false);
}

/// The driver-facing words for a photo lock, by the server's reason.
String photoSuspendedMessage(String? reason) => switch (reason) {
  'timeout' =>
    "Going online is paused because the photo check wasn't finished in "
        "time. Contact support and we'll get you back on the road.",
  'rejected' =>
    "Going online is paused because we couldn't match your recent selfies "
        "to your profile photo. Contact support and we'll sort it out.",
  _ =>
    'Going online is paused until our team reviews your photo '
        'verification. Contact support.',
};
