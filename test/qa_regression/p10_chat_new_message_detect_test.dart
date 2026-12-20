// P10-04: new-message detection by the newest message, not the list length.
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/chat/chat_service.dart';
import 'package:riden_driver_app/chat/chat_sheet.dart';

ChatMessage m(int i, {String id = ''}) => ChatMessage(
  id: id.isEmpty ? 'm$i' : id,
  senderId: 'p',
  text: 'msg $i',
  createdAt: DateTime.utc(2026, 10, 10, 10, 0, i),
  isMe: false,
);

List<ChatMessage> window(int from, int to) => [
  for (var i = from; i < to; i++) m(i),
];

void main() {
  test('at the 50-message cap a new newest message is detected', () {
    expect(hasNewerMessage(window(0, 50), window(1, 51)), isTrue);
  });

  test('same page again is not new', () {
    expect(hasNewerMessage(window(0, 50), window(0, 50)), isFalse);
  });

  test('growth below the cap is still detected', () {
    expect(hasNewerMessage(window(0, 10), window(0, 11)), isTrue);
  });

  test('first load counts, an empty reply does not', () {
    expect(hasNewerMessage(const [], window(0, 3)), isTrue);
    expect(hasNewerMessage(window(0, 3), const []), isFalse);
  });

  test('newest message removed (older one now last) is not new', () {
    expect(hasNewerMessage(window(0, 5), window(0, 4)), isFalse);
  });

  test('every newly arrived incoming message is returned once', () {
    final previous = [m(1), m(2)];
    final next = [m(1), m(2), m(3), m(4)];
    expect(newIncomingMessages(previous, next).map((message) => message.id), [
      'm3',
      'm4',
    ]);
    expect(newIncomingMessages(next, next), isEmpty);
  });

  test('outgoing messages are never treated as incoming', () {
    final sent = ChatMessage(
      id: 'sent-1',
      senderId: 'driver',
      text: 'On my way',
      createdAt: DateTime.utc(2026, 10, 10),
      isMe: true,
    );
    expect(newIncomingMessages(const [], [sent]), isEmpty);
  });
}
