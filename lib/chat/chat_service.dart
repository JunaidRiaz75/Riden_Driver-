import 'dart:convert';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/lost_item.dart' show parseLostItemTime;
import 'package:riden_driver_app/utils/debug_log.dart';

/// A single ride chat message from `ChatMessageResponse`.
class ChatMessage {
  final String id;
  final String senderId;
  final String text;
  final DateTime createdAt;
  final bool isMe;

  /// Raw `sender_type` from the API ("ai", "system", "admin", "driver"...);
  /// empty when the server does not send it (today's behaviour).
  final String senderType;

  /// Staff display name (`sender_name`), used for "{first name} · Riden Support".
  final String senderName;

  /// What the support AI did on this message (`ai_actions`).
  final List<AiAction> aiActions;

  /// The other side has read it (`is_read` / `read_at`); drives the ticks.
  final bool isRead;

  String get notificationKey => id.isNotEmpty
      ? id
      : '$senderId:${createdAt.toIso8601String()}:$text';

  ChatMessage({
    required this.id,
    required this.senderId,
    required this.text,
    required this.createdAt,
    required this.isMe,
    this.senderType = '',
    this.senderName = '',
    this.aiActions = const [],
    this.isRead = false,
  });

  bool get isAi => senderType == 'ai';

  /// The fixed "AI is down" reply.
  bool get isAutomated =>
      senderType == 'system' || senderType == 'automated';

  /// A person on the support team (not the driver, not AI/automated).
  bool get isStaff =>
      !isMe && !isAi && !isAutomated && _staffTypes.contains(senderType);

  static const _staffTypes = {'staff', 'admin', 'support', 'agent', 'human'};
}

/// One thing the support AI did, shown as a chip under its bubble.
class AiAction {
  final String type;
  final String status;
  final String refId;
  final String label;

  const AiAction({
    required this.type,
    required this.status,
    required this.refId,
    required this.label,
  });

  /// Tolerant: anything that is not a map with a label is dropped.
  static AiAction? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final label = raw['label']?.toString().trim() ?? '';
    if (label.isEmpty) return null;
    return AiAction(
      type: raw['type']?.toString() ?? '',
      status: raw['status']?.toString().toLowerCase() ?? '',
      refId: raw['ref_id']?.toString() ?? '',
      label: label,
    );
  }

  static const _muted = {
    'failed', 'error', 'declined', 'refused', 'pending', 'queued',
    'in_progress', 'processing',
  };

  /// Failed / pending actions are muted and carry no check mark.
  bool get isMuted => _muted.contains(status);

  /// Drivers never see discount UI, even if the server sent one.
  bool get isDiscount => type.toLowerCase().contains('discount');
}

/// Result of "Talk to a person".
enum HumanRequestResult { requested, unavailable, failed }

/// REST client for the ride chat endpoints:
///   POST /rides/{id}/messages         (send)
///   GET  /rides/{id}/messages         (history)
///   POST /rides/{id}/messages/read    (mark read)
///   POST /rides/{id}/messages/typing  (typing indicator)
class ChatService {
  final AuthController _auth = Get.find<AuthController>();

  String get _token => _auth.token.value;

  /// Public accessor for the realtime WebSocket connection.
  String get authToken => _auth.token.value;

  /// Current user id, taken from the JWT `sub` claim (matches `sender_id`).
  String get myId {
    final fromToken = _decodeJwtSub(_token);
    return fromToken.isNotEmpty ? fromToken : _auth.userId.value;
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (_token.isNotEmpty) 'Authorization': 'Bearer $_token',
      };

  /// Sends a request; on a 401 refreshes the session once (shared with every
  /// other caller) and sends it again with the new token. Without this the
  /// 4 s Instant Support poll kept failing after the access token expired and
  /// support replies stopped arriving.
  Future<http.Response> _authed(Future<http.Response> Function() send) async {
    final res = await send();
    if (res.statusCode == 401 && _token.isNotEmpty && await _auth.refreshToken()) {
      return send();
    }
    return res;
  }

  /// Sentinel ride id ChatSheet uses for the Instant Support chat — routed to
  /// the real ticket-based /support/messages endpoints (what the admin
  /// support portal actually reads from), not a ride thread. Real ride ids
  /// never equal this literal string.
  static const String supportSentinel = 'support';
  bool _isSupport(String rideId) => rideId == supportSentinel;

  /// Null means the fetch FAILED (offline, 5xx) — distinct from an empty
  /// thread, so one failed poll can't wipe the messages already on screen.
  Future<List<ChatMessage>?> fetchMessages(String rideId, {int limit = 50}) async {
    try {
      final uri = _isSupport(rideId)
          ? Uri.parse('${ApiConstants.supportMessagesEndpoint}?limit=$limit')
          : Uri.parse('${ApiConstants.rideMessagesEndpoint(rideId)}?limit=$limit');
      final res = await _authed(() => http.get(uri, headers: _headers));
      if (res.statusCode == 200) {
        final me = myId;
        final decoded = json.decode(res.body);
        final list = decoded is List ? decoded : const [];
        final msgs = list
            .map((e) => _fromJson(e as Map<String, dynamic>, me))
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        return msgs;
      }
      // ignore: avoid_print
      debugLog('Chat fetch failed ${res.statusCode}: ${res.body}');
    } catch (e) {
      // ignore: avoid_print
      debugLog('Chat fetch error: $e');
    }
    return null;
  }

  /// From `GET /support/ticket`: "open" / "closed" ('' = unknown) and when
  /// support last read the thread.
  String ticketStatus = '';
  DateTime? lastStaffReadAt;

  bool get ticketClosed => ticketStatus == 'closed';

  // An older API has no /support/ticket: remembered for the session.
  static bool _ticketRouteMissing = false;

  @visibleForTesting
  static void resetTicketRouteMemo() => _ticketRouteMissing = false;

  /// Reads the support ticket's status and staff read time. A 404 is
  /// remembered (frames and per-message read flags carry on); any other
  /// failure keeps the last values.
  Future<void> fetchTicket() async {
    if (_ticketRouteMissing) return;
    try {
      final res = await _authed(() => http.get(
          Uri.parse(ApiConstants.supportTicketEndpoint),
          headers: _headers));
      if (res.statusCode == 404) {
        _ticketRouteMissing = true;
      } else if (res.statusCode == 200) {
        final body = json.decode(res.body);
        if (body is Map) {
          ticketStatus =
              body['status']?.toString().toLowerCase().trim() ?? '';
          lastStaffReadAt =
              parseLostItemTime(body['last_staff_read_at'])?.toLocal();
        }
      }
    } catch (_) {}
  }

  /// Why the last [sendMessage] failed, in the server's words when it gave
  /// any (e.g. "This trip is over, so its chat and calls are closed…").
  String? lastError;

  Future<ChatMessage?> sendMessage(String rideId, String text) async {
    lastError = null;
    try {
      final uri = _isSupport(rideId)
          ? Uri.parse(ApiConstants.supportMessagesEndpoint)
          : Uri.parse(ApiConstants.rideMessagesEndpoint(rideId));
      final body = _isSupport(rideId)
          ? {'text': text}
          : {'ride_id': rideId, 'text': text};
      final res = await _authed(
          () => http.post(uri, headers: _headers, body: json.encode(body)));
      if (res.statusCode == 200 || res.statusCode == 201) {
        return _fromJson(json.decode(res.body) as Map<String, dynamic>, myId);
      }
      // ignore: avoid_print
      debugLog('Chat send failed ${res.statusCode}: ${res.body}');
      try {
        final d = json.decode(res.body);
        if (d is Map && d['detail'] is String) lastError = d['detail'] as String;
      } catch (_) {}
    } catch (e) {
      // ignore: avoid_print
      debugLog('Chat send error: $e');
    }
    lastError ??= 'Check your connection and try again.';
    return null;
  }

  Future<void> markRead(String rideId) async {
    try {
      final uri = _isSupport(rideId)
          ? Uri.parse(ApiConstants.supportMessagesReadEndpoint)
          : Uri.parse(ApiConstants.rideMessagesReadEndpoint(rideId));
      await _authed(() => http.post(uri, headers: _headers));
    } catch (_) {}
  }

  Future<void> sendTyping(String rideId, bool isTyping) async {
    try {
      final uri = _isSupport(rideId)
          ? Uri.parse(ApiConstants.supportMessagesTypingEndpoint)
          : Uri.parse(ApiConstants.rideMessagesTypingEndpoint(rideId));
      await http.post(uri, headers: _headers, body: json.encode({'is_typing': isTyping}));
    } catch (_) {}
  }

  /// `POST /support/request-human`. 404 = the server has no such endpoint
  /// yet, so the caller hides the link.
  Future<HumanRequestResult> requestHuman() async {
    try {
      final res = await _authed(() => http.post(
            Uri.parse(ApiConstants.supportRequestHumanEndpoint),
            headers: _headers,
            body: json.encode({}),
          ));
      if (res.statusCode == 404) return HumanRequestResult.unavailable;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return HumanRequestResult.requested;
      }
    } catch (_) {}
    return HumanRequestResult.failed;
  }

  @visibleForTesting
  ChatMessage parseMessage(Map<String, dynamic> j, String me) =>
      _fromJson(j, me);

  ChatMessage _fromJson(Map<String, dynamic> j, String me) {
    final sender = j['sender_id']?.toString() ?? '';
    final type = j['sender_type']?.toString().toLowerCase().trim() ?? '';
    final actions = j['ai_actions'];
    final fromServer = type == 'ai' || type == 'system' || type == 'automated';
    return ChatMessage(
      senderType: type,
      senderName: (j['sender_name'] ?? j['sender_first_name'] ?? '')
          .toString()
          .trim(),
      aiActions: actions is List
          ? actions.map(AiAction.tryParse).whereType<AiAction>().toList()
          : const [],
      isRead: j['is_read'] == true || j['read_at'] != null,
      id: j['id']?.toString() ?? '',
      senderId: sender,
      text: j['text']?.toString() ?? '',
      createdAt: parseLostItemTime(j['created_at'])?.toLocal() ??
          DateTime.now(),
      isMe: !fromServer && sender.isNotEmpty && sender == me,
    );
  }
}

/// Decodes the `sub` claim from a JWT without verifying the signature.
String _decodeJwtSub(String token) {
  try {
    final parts = token.split('.');
    if (parts.length != 3) return '';
    var payload = parts[1].replaceAll('-', '+').replaceAll('_', '/');
    while (payload.length % 4 != 0) {
      payload += '=';
    }
    final map = json.decode(utf8.decode(base64.decode(payload))) as Map<String, dynamic>;
    return map['sub']?.toString() ?? '';
  } catch (_) {
    return '';
  }
}
