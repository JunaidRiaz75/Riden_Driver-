/// One message in a complaint's conversation with support
/// (`GET /driver/complaints/{id}/messages`).
///
/// The complaint's own description is the implicit first message; these are
/// what comes after it. Pure Dart so parsing can be unit tested.
library;

import 'package:riden_driver_app/models/lost_item.dart' show parseLostItemTime;

class ComplaintMessage {
  final String id;

  /// "driver" or "admin" (support). The backend's `sender_role`.
  final String senderRole;
  final String text;
  final DateTime? createdAt;

  const ComplaintMessage({
    required this.id,
    required this.senderRole,
    required this.text,
    this.createdAt,
  });

  bool get fromDriver => senderRole == 'driver';

  /// Parses one `ComplaintMessageResponse`. Non-text messages (an image or
  /// file) fall back to their file name so the bubble isn't empty.
  factory ComplaintMessage.fromJson(Map<String, dynamic> json) {
    final text = json['text']?.toString();
    final fileName = json['file_name']?.toString();
    return ComplaintMessage(
      id: json['id']?.toString() ?? '',
      senderRole: json['sender_role']?.toString() ?? '',
      text: (text != null && text.isNotEmpty)
          ? text
          : (fileName != null && fileName.isNotEmpty ? fileName : ''),
      // The API sends naive UTC timestamps; read them as UTC.
      createdAt: parseLostItemTime(json['created_at']),
    );
  }

  /// Parses the list endpoint's body (a bare JSON list; an `{items: [...]}`
  /// envelope is accepted too).
  static List<ComplaintMessage> listFromJson(Object? data) {
    final list = data is List
        ? data
        : (data is Map ? (data['items'] as List? ?? const []) : const []);
    return list
        .whereType<Map>()
        .map((e) => ComplaintMessage.fromJson(Map<String, dynamic>.from(e)))
        .where((m) => m.text.isNotEmpty)
        .toList();
  }

  /// The thread as shown: the API messages (already oldest first), plus support's
  /// [adminResponse] as a final reply when no message carries it. A reply
  /// sent through the console's "respond" action only sets `admin_response`
  /// on the complaint and never becomes a message; the thread path keeps the
  /// two in sync, so a matching admin message means it's already shown.
  static List<ComplaintMessage> thread(
    List<ComplaintMessage> messages, {
    String? adminResponse,
  }) {
    final out = [...messages];
    final reply = adminResponse?.trim() ?? '';
    if (reply.isNotEmpty &&
        !out.any((m) => !m.fromDriver && m.text.trim() == reply)) {
      out.add(ComplaintMessage(
        id: 'admin_response',
        senderRole: 'admin',
        text: reply,
      ));
    }
    return out;
  }
}
