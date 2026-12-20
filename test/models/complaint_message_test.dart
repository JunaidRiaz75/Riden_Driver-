import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/complaint_message.dart';
import 'package:riden_driver_app/models/support_ticket_model.dart';

void main() {
  Map<String, dynamic> msg(String id, String role, String text,
          [String at = '2026-10-01T10:00:00']) =>
      {
        'id': id,
        'complaint_id': 'c1',
        'sender_id': 'u1',
        'sender_role': role,
        'message_type': 'text',
        'text': text,
        'media_url': null,
        'file_name': null,
        'created_at': at,
      };

  group('ComplaintMessage', () {
    test('parses a ComplaintMessageResponse, naive timestamps as UTC', () {
      final m = ComplaintMessage.fromJson(msg('m1', 'admin', 'Looking into it'));
      expect(m.id, 'm1');
      expect(m.fromDriver, isFalse);
      expect(m.text, 'Looking into it');
      expect(m.createdAt, DateTime.utc(2026, 10, 1, 10));
    });

    test('a file message without text shows its file name', () {
      final m = ComplaintMessage.fromJson(
          {...msg('m2', 'driver', ''), 'text': null, 'file_name': 'receipt.png'});
      expect(m.text, 'receipt.png');
    });

    test('listFromJson reads the bare list (and an items envelope)', () {
      final list = [msg('a', 'driver', 'hi'), msg('b', 'admin', 'hello')];
      expect(ComplaintMessage.listFromJson(list).map((m) => m.id), ['a', 'b']);
      expect(
          ComplaintMessage.listFromJson({'items': list}).map((m) => m.id), ['a', 'b']);
      expect(ComplaintMessage.listFromJson('nope'), isEmpty);
    });
  });

  group('thread', () {
    final driver = ComplaintMessage.fromJson(msg('a', 'driver', 'Any update?'));
    final admin = ComplaintMessage.fromJson(msg('b', 'admin', 'Refund issued.'));

    test('no admin_response: the messages as they are', () {
      expect(ComplaintMessage.thread([driver, admin]), [driver, admin]);
    });

    test('admin_response already in the thread is not repeated', () {
      final t = ComplaintMessage.thread([driver, admin],
          adminResponse: ' Refund issued. ');
      expect(t, [driver, admin]);
    });

    test('a console "respond" reply (no message) is shown as support', () {
      final t = ComplaintMessage.thread([driver], adminResponse: 'We called you.');
      expect(t.length, 2);
      expect(t.last.fromDriver, isFalse);
      expect(t.last.text, 'We called you.');
    });

    test('the driver saying the same words does not hide support\'s reply', () {
      final echo = ComplaintMessage.fromJson(msg('c', 'driver', 'OK'));
      final t = ComplaintMessage.thread([echo], adminResponse: 'OK');
      expect(t.length, 2);
    });
  });

  group('SupportTicketModel', () {
    test('reads complaint_number and admin_response; no booking id', () {
      final t = SupportTicketModel.fromJson({
        'id': 'c1',
        'complaint_number': 'CMP-1001',
        'complaint_type': 'payment',
        'title': 'Missing tip',
        'description': 'The tip from my last ride is missing.',
        'status': 'in_progress',
        'admin_response': 'Checking with finance.',
        'created_at': '2026-10-01T10:00:00',
      });
      expect(t.complaintNumber, 'CMP-1001');
      expect(t.adminResponse, 'Checking with finance.');
      expect(t.status, 'in_progress');
    });
  });
}
