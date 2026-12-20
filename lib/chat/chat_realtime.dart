import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';

/// What a chat frame means to an open chat sheet.
enum ChatRealtimeKind { message, typing, read, closed }

/// One realtime chat frame, from the driver socket or a ride-chat socket.
class ChatRealtimeEvent {
  final ChatRealtimeKind kind;

  /// True for the Instant Support thread; false for a ride chat.
  final bool support;
  final String rideId;

  /// Who typed / who read; empty when the frame did not say.
  final String userId;
  final bool isTyping;

  const ChatRealtimeEvent({
    required this.kind,
    required this.support,
    this.rideId = '',
    this.userId = '',
    this.isTyping = false,
  });

  /// Tolerant parse of a decoded frame (flat, or nested under `payload`).
  /// Null for any event a chat sheet does not care about.
  static ChatRealtimeEvent? fromFrame(Map<String, dynamic> frame) {
    final inner = frame['payload'];
    final p = <String, dynamic>{
      if (inner is Map) ...inner.cast<String, dynamic>(),
      ...frame,
    };
    final event = p['event']?.toString() ?? '';
    final kind = _kinds[event];
    if (kind == null) return null;
    return ChatRealtimeEvent(
      kind: kind,
      support: event.startsWith('support_'),
      rideId: p['ride_id']?.toString() ?? '',
      userId: (p['user_id'] ?? p['reader_id'] ?? '').toString(),
      isTyping: p['is_typing'] == true,
    );
  }

  /// Parses a raw socket string; null when it is not JSON or not a chat event.
  static ChatRealtimeEvent? parseRaw(dynamic data) {
    try {
      final map = jsonDecode(data as String);
      return map is Map<String, dynamic> ? fromFrame(map) : null;
    } catch (_) {
      return null;
    }
  }

  static const _kinds = {
    'support_message': ChatRealtimeKind.message,
    'ride_message': ChatRealtimeKind.message,
    'support_typing': ChatRealtimeKind.typing,
    'typing': ChatRealtimeKind.typing,
    'support_messages_read': ChatRealtimeKind.read,
    'messages_read': ChatRealtimeKind.read,
    'support_ticket_closed': ChatRealtimeKind.closed,
  };
}

/// Fan-out between the driver socket and whichever chat sheet is open, plus
/// whether that socket is currently live (the support poll slows down then).
class ChatRealtime {
  ChatRealtime._();
  static final ChatRealtime I = ChatRealtime._();

  final StreamController<ChatRealtimeEvent> _events =
      StreamController<ChatRealtimeEvent>.broadcast();

  Stream<ChatRealtimeEvent> get events => _events.stream;

  /// True while the driver socket is connected.
  final ValueNotifier<bool> socketConnected = ValueNotifier<bool>(false);

  /// Routes a decoded socket frame; ignored when it is not a chat event.
  void receive(Map<String, dynamic> frame) {
    final e = ChatRealtimeEvent.fromFrame(frame);
    if (e != null) _events.add(e);
  }
}
