import 'package:flutter/foundation.dart';

/// The voice-liveness verdict ARSB M-02 returns after a check-in recording.
enum LivenessVerdict { pass, fail, retry }

/// `{"liveness": "pass" | "fail" | "retry", "liveness_reason": "..."}` (the
/// M-02 LIVENESS frame; `liveness_reason` is null for a pass and a hard fail).
///
/// [reason] is the server's own driver-facing sentence for a retry
/// ("Too much background noise - find a quieter spot"); it is shown as sent.
@immutable
class LivenessResult {
  const LivenessResult(this.verdict, {this.reason});

  final LivenessVerdict verdict;
  final String? reason;

  /// Null when the body has no recognisable `liveness` value (callers then
  /// treat it like a failed read).
  static LivenessResult? tryParse(Object? json) {
    if (json is! Map) return null;
    final verdict = switch (json['liveness']?.toString().trim().toLowerCase()) {
      'pass' => LivenessVerdict.pass,
      'fail' => LivenessVerdict.fail,
      'retry' => LivenessVerdict.retry,
      _ => null,
    };
    if (verdict == null) return null;
    final reason = json['liveness_reason']?.toString().trim();
    return LivenessResult(
      verdict,
      reason: (reason == null || reason.isEmpty || reason == 'null')
          ? null
          : reason,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LivenessResult &&
      other.verdict == verdict &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(verdict, reason);

  @override
  String toString() => 'LivenessResult($verdict, $reason)';
}
