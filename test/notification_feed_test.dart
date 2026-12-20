import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:riden_driver_app/controllers/notification_controller.dart';

/// The bell used to be a local, SharedPreferences-backed activity log built
/// from events the app observed itself. It is server-owned now — every entry
/// comes from GET /notifications and read state is written back — so these
/// cover the mapping and the read/badge behaviour that replaced it.
///
/// No token is set, so the controller's network calls return early: the read
/// helpers are exercised without touching the API.
Map<String, dynamic> serverRow({
  String id = 'n1',
  String title = 'Document requested',
  String body = 'Please upload your insurance.',
  String type = 'document_request',
  bool isRead = false,
  String createdAt = '2026-09-06T10:00:00Z',
  Map<String, dynamic>? data,
}) =>
    {
      'id': id,
      'title': title,
      'body': body,
      'type': type,
      'is_read': isRead,
      'created_at': createdAt,
      'data': ?data,
    };

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Get.reset();
  });

  test('a server row maps onto the tile shape', () {
    final n = AppNotificationModel.fromServer(serverRow());
    expect(n.id, 'n1');
    expect(n.title, 'Document requested');
    // NotificationOut calls it `body`; the tile renders `message`.
    expect(n.message, 'Please upload your insurance.');
    // `type` drives the leading icon.
    expect(n.icon, 'document_request');
    expect(n.isRead, isFalse);
  });

  test('created_at is parsed and localised', () {
    final n = AppNotificationModel.fromServer(
      serverRow(createdAt: '2026-09-06T10:00:00Z'),
    );
    expect(n.timestamp.isUtc, isFalse);
    expect(n.timestamp.millisecondsSinceEpoch,
        DateTime.parse('2026-09-06T10:00:00Z').millisecondsSinceEpoch);
  });

  test('an unparseable created_at does not lose the row', () {
    final n = AppNotificationModel.fromServer(serverRow(createdAt: 'not-a-date'));
    expect(n.id, 'n1');
  });

  test('the push payload is carried through for tap routing', () {
    final n = AppNotificationModel.fromServer(
      serverRow(data: {'ride_id': 'r42', 'type': 'ride'}),
    );
    expect(n.data['ride_id'], 'r42');
  });

  test('a row with no payload routes nowhere rather than crashing', () {
    final n = AppNotificationModel.fromServer(serverRow());
    expect(n.data, isEmpty);
  });

  test('marking one read clears it and drops the badge', () {
    final c = Get.put(NotificationController());
    c.notifications.assignAll([
      AppNotificationModel.fromServer(serverRow(id: 'a')),
      AppNotificationModel.fromServer(serverRow(id: 'b')),
    ]);
    c.unreadCount.value = 2;

    c.markAsRead('a');

    expect(c.notifications.firstWhere((n) => n.id == 'a').isRead, isTrue);
    expect(c.notifications.firstWhere((n) => n.id == 'b').isRead, isFalse);
    expect(c.unreadCount.value, 1);
  });

  test('marking read twice does not double-count', () {
    final c = Get.put(NotificationController());
    c.notifications.assignAll([AppNotificationModel.fromServer(serverRow(id: 'a'))]);
    c.unreadCount.value = 1;

    c.markAsRead('a');
    c.markAsRead('a');

    expect(c.unreadCount.value, 0);
  });

  test('mark-all clears every entry and the badge', () {
    final c = Get.put(NotificationController());
    c.notifications.assignAll([
      AppNotificationModel.fromServer(serverRow(id: 'a')),
      AppNotificationModel.fromServer(serverRow(id: 'b', isRead: true)),
      AppNotificationModel.fromServer(serverRow(id: 'c')),
    ]);
    c.unreadCount.value = 2;

    c.markAllAsRead();

    expect(c.notifications.every((n) => n.isRead), isTrue);
    expect(c.unreadCount.value, 0);
  });

  test('an already-read entry is left alone', () {
    final c = Get.put(NotificationController());
    c.notifications.assignAll([
      AppNotificationModel.fromServer(serverRow(id: 'a', isRead: true)),
    ]);
    c.unreadCount.value = 0;

    c.markAsRead('a');

    expect(c.unreadCount.value, 0);
  });

  test('nothing is read from the device — the feed starts empty', () async {
    final c = Get.put(NotificationController());
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.notifications, isEmpty);
    expect(c.unreadCount.value, 0);
  });
}
