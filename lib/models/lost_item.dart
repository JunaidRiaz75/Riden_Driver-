/// Models for the lost-item chat: a passenger reported something left in the
/// car, and driver and passenger talk in-app (no phone numbers).
///
/// Pure Dart (no Flutter, no GetX) so parsing can be unit tested.
library;

/// Matches a trailing timezone designator ("Z", "+05:00", "-0800").
final RegExp _hasZone = RegExp(
  r'(Z|[+-]\d{2}(:?\d{2})?)$',
  caseSensitive: false,
);

/// Parses a timestamp from either source: the REST API sends ISO-8601 strings,
/// the Realtime Database may hold an ISO string or epoch milliseconds (a
/// server timestamp). A string with no zone designator is read as UTC — the
/// backend stores UTC, and Dart would otherwise read it as device-local time
/// and skew every message by the phone's UTC offset.
DateTime? parseLostItemTime(Object? raw) {
  if (raw == null) return null;
  if (raw is num) {
    final n = raw.toInt();
    // Epoch seconds are ~1.7e9; epoch milliseconds ~1.7e12.
    return DateTime.fromMillisecondsSinceEpoch(
      n < 100000000000 ? n * 1000 : n,
      isUtc: true,
    );
  }
  var s = raw.toString().trim();
  if (s.isEmpty) return null;
  final asNum = num.tryParse(s);
  if (asNum != null) return parseLostItemTime(asNum);
  if (!_hasZone.hasMatch(s)) s = '${s}Z';
  return DateTime.tryParse(s);
}

/// One chat message. [id] is the REST message id, which is also the Realtime
/// Database push key, so a message seen through both channels merges.
class LostItemMessage {
  final String id;

  /// "driver" or "passenger".
  final String senderRole;
  final String text;
  final DateTime timestamp;

  const LostItemMessage({
    required this.id,
    required this.senderRole,
    required this.text,
    required this.timestamp,
  });

  bool get isDriver => senderRole == 'driver';

  /// Same sender, text and instant. Used only as a second dedupe key, in case
  /// the REST id and the Realtime Database key ever differ.
  String get signature =>
      '$senderRole|$text|${timestamp.millisecondsSinceEpoch}';

  /// Parses one message from REST (`id` in the object) or from the Realtime
  /// Database (the push key is the map key — pass it as [fallbackId]).
  /// Returns null for anything that isn't a usable message.
  static LostItemMessage? tryParse(Object? raw, {String? fallbackId}) {
    if (raw is! Map) return null;
    final text = raw['text']?.toString() ?? '';
    if (text.isEmpty) return null;
    final id = (raw['id']?.toString().isNotEmpty ?? false)
        ? raw['id'].toString()
        : (fallbackId ?? '');
    if (id.isEmpty) return null;
    final ts = parseLostItemTime(raw['timestamp']);
    if (ts == null) return null;
    final role = raw['sender_role']?.toString().toLowerCase() ?? '';
    return LostItemMessage(
      id: id,
      senderRole: role == 'driver' ? 'driver' : 'passenger',
      text: text,
      timestamp: ts,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LostItemMessage &&
      other.id == id &&
      other.senderRole == senderRole &&
      other.text == text &&
      other.timestamp.millisecondsSinceEpoch ==
          timestamp.millisecondsSinceEpoch;

  @override
  int get hashCode =>
      Object.hash(id, senderRole, text, timestamp.millisecondsSinceEpoch);
}

/// The `chat` block of the thread: whether the realtime channel exists.
class LostItemChatInfo {
  /// False when the backend has no Firebase configured — the thread still
  /// works over REST, the app just polls instead of listening.
  final bool enabled;
  final String? firebasePath;
  final String? databaseUrl;

  const LostItemChatInfo({
    required this.enabled,
    this.firebasePath,
    this.databaseUrl,
  });

  static LostItemChatInfo fromJson(Object? raw) {
    if (raw is! Map) return const LostItemChatInfo(enabled: false);
    String? str(Object? v) {
      final s = v?.toString().trim() ?? '';
      return s.isEmpty ? null : s;
    }

    return LostItemChatInfo(
      enabled: raw['enabled'] == true,
      firebasePath: str(raw['firebase_path']),
      databaseUrl: str(raw['database_url']),
    );
  }
}

/// A lost-item case and its thread, from `GET /rides/{id}/lost-item`.
class LostItemCase {
  final String caseId;
  final String caseNumber;
  final String rideId;

  /// open | resolved | expired.
  final String status;
  final String description;
  final DateTime? expiresAt;
  final LostItemChatInfo chat;
  final List<LostItemMessage> messages;

  const LostItemCase({
    required this.caseId,
    required this.caseNumber,
    required this.rideId,
    required this.status,
    required this.description,
    required this.expiresAt,
    required this.chat,
    required this.messages,
  });

  /// Closed for chat: resolved, expired, or past its expiry time.
  bool isClosedAt(DateTime now) =>
      status != 'open' || (expiresAt != null && !now.isBefore(expiresAt!));

  factory LostItemCase.fromJson(Map<String, dynamic> j) {
    final msgs = <LostItemMessage>[];
    final raw = j['messages'];
    if (raw is List) {
      for (final m in raw) {
        final parsed = LostItemMessage.tryParse(m);
        if (parsed != null) msgs.add(parsed);
      }
    }
    final status = j['status']?.toString().toLowerCase() ?? 'open';
    return LostItemCase(
      caseId: j['case_id']?.toString() ?? '',
      caseNumber: j['case_number']?.toString() ?? '',
      rideId: j['ride_id']?.toString() ?? '',
      status: status.isEmpty ? 'open' : status,
      description: j['description']?.toString() ?? '',
      expiresAt: parseLostItemTime(j['expires_at']),
      chat: LostItemChatInfo.fromJson(j['chat']),
      messages: msgs,
    );
  }
}

/// `POST /lost-item/firebase-token`: a Firebase CUSTOM token for this user.
class LostItemFirebaseToken {
  final String token;

  /// The platform user id the token signs in as.
  final String uid;
  final int expiresInSeconds;
  final String? databaseUrl;

  const LostItemFirebaseToken({
    required this.token,
    required this.uid,
    required this.expiresInSeconds,
    this.databaseUrl,
  });

  factory LostItemFirebaseToken.fromJson(Map<String, dynamic> j) {
    final db = j['database_url']?.toString().trim() ?? '';
    return LostItemFirebaseToken(
      token: j['token']?.toString() ?? '',
      uid: j['uid']?.toString() ?? '',
      expiresInSeconds: (j['expires_in'] as num?)?.toInt() ?? 3600,
      databaseUrl: db.isEmpty ? null : db,
    );
  }
}

enum LostItemFailureKind {
  /// Offline, timed out, or the connection dropped.
  network,

  /// 401 even after the session refresh.
  unauthorized,

  /// 403: not a participant of this ride.
  forbidden,

  /// 404: no lost-item thread on this ride.
  notFound,

  /// 409: the chat is resolved or expired.
  closed,

  /// 422: the server rejected the message body.
  invalid,

  /// 429: too many messages.
  rateLimited,

  /// 503: the backend feature (e.g. Firebase) isn't configured.
  unavailable,

  /// Other 5xx or an unreadable response.
  server,

  other,
}

/// A failed lost-item call, with a message that is safe to show the driver.
class LostItemFailure implements Exception {
  final LostItemFailureKind kind;
  final String message;
  final int? statusCode;

  const LostItemFailure(this.kind, this.message, {this.statusCode});

  @override
  String toString() => message;
}
