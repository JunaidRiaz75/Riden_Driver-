import 'package:flutter/foundation.dart';

/// How a hint is dressed: a blue info circle or an amber warning triangle.
enum MatchingHintSeverity { info, warning }

/// One advisory card for a waiting driver ("Busy near Kitsilano, ~12 min
/// wait"): a [message] and, optionally, the zone it is about.
///
/// CONTRACT-FIRST (the endpoint does not exist yet). Accepted shapes of
/// `GET /drivers/me/matching-hints`: `{"hints": [..]}` or a bare list, each hint
/// `{"id", "message", "zone_label", "severity": "info" | "warning"}`; the
/// severity may also arrive as `type`, `level` or `kind`. A hint with no
/// message is dropped.
@immutable
class MatchingHint {
  const MatchingHint({
    required this.id,
    required this.message,
    this.zoneLabel,
    this.severity = MatchingHintSeverity.info,
  });

  /// The server's id, or a stable one made from the text when it sent none, so
  /// a hint dismissed once is not shown again on the next poll.
  final String id;
  final String message;
  final String? zoneLabel;
  final MatchingHintSeverity severity;

  bool get isWarning => severity == MatchingHintSeverity.warning;

  static MatchingHint? tryParse(Object? json) {
    if (json is! Map) return null;
    final message = json['message']?.toString().trim() ?? '';
    if (message.isEmpty || message == 'null') return null;
    final zoneRaw = (json['zone_label'] ?? json['zone'])?.toString().trim();
    final zone = (zoneRaw == null || zoneRaw.isEmpty || zoneRaw == 'null')
        ? null
        : zoneRaw;
    final idRaw = json['id']?.toString().trim() ?? '';
    final sev =
        (json['severity'] ?? json['level'] ?? json['type'] ?? json['kind'])
            ?.toString()
            .trim()
            .toLowerCase();
    return MatchingHint(
      id: idRaw.isEmpty ? '$message|${zone ?? ''}' : idRaw,
      message: message,
      zoneLabel: zone,
      severity: (sev == 'warning' || sev == 'warn' || sev == 'caution')
          ? MatchingHintSeverity.warning
          : MatchingHintSeverity.info,
    );
  }

  /// Every readable hint in a response body, in the order sent; unreadable
  /// rows are skipped and a body of the wrong shape is empty.
  static List<MatchingHint> parseResponse(Object? body) {
    final rows = body is Map
        ? body['hints']
        : body is List
        ? body
        : null;
    if (rows is! List) return const [];
    final seen = <String>{};
    return [
      for (final row in rows)
        if (tryParse(row) case final hint? when seen.add(hint.id)) hint,
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is MatchingHint &&
      other.id == id &&
      other.message == message &&
      other.zoneLabel == zoneLabel &&
      other.severity == severity;

  @override
  int get hashCode => Object.hash(id, message, zoneLabel, severity);

  @override
  String toString() => 'MatchingHint($id, $severity, $message)';
}
