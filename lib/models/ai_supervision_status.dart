import 'package:flutter/foundation.dart';

/// What the driver is told about the ARSB's AI supervision.
enum AiSupervisionState {
  /// The AI safety system is monitoring rides.
  active,

  /// AI monitoring is paused; standard safety protocols still apply.
  manual,

  /// The status could not be read (an error, a 403, an unreadable body).
  /// Shown as nothing at all.
  unknown,
}

/// The AI-supervision status, parsed from the status endpoint's body.
///
/// Two shapes are understood:
///  * the driver-readable `GET /status/ai`: `{"ai_enabled": bool,
///    "message": str|null}` (the server already folds the grace period into
///    `ai_enabled`);
///  * the admin API's shape (`GET /ops/ai-status`), still tolerated:
///    `effective` is what the ARSB does right now, `enabled` is what was
///    requested (they differ during a pending switch-off), and
///    `pending_off_at`, `grace_seconds`, ... are ignored here.
/// `effective` wins over `ai_enabled`, which wins over `enabled`.
@immutable
class AiSupervisionStatus {
  const AiSupervisionStatus(this.state);

  final AiSupervisionState state;

  bool get isKnown => state != AiSupervisionState.unknown;

  /// Null when [body] carries no readable on/off value.
  static AiSupervisionStatus? tryParse(Object? body) {
    if (body is! Map) return null;
    for (final key in const ['effective', 'ai_enabled', 'enabled']) {
      final on = _flag(body[key]);
      if (on != null) {
        return AiSupervisionStatus(
          on ? AiSupervisionState.active : AiSupervisionState.manual,
        );
      }
    }
    return null;
  }

  static bool? _flag(Object? v) {
    if (v is bool) return v;
    if (v is String) {
      final s = v.trim().toLowerCase();
      if (s == 'true') return true;
      if (s == 'false') return false;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is AiSupervisionStatus && other.state == state;

  @override
  int get hashCode => state.hashCode;

  @override
  String toString() => 'AiSupervisionStatus($state)';
}
