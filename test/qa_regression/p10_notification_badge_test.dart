// P10-01/02: the bell badge is the server's unread_count (covers rows beyond
// the 50-row page) but the read helpers recompute/skip from the page only.
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';

AppNotificationModel row(String id, {bool read = false}) =>
    AppNotificationModel.fromServer({
      'id': id, 'title': 't', 'body': 'b', 'type': 'x',
      'is_read': read, 'created_at': '2026-10-01T10:00:00Z',
    });

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Get.reset();
  });

  test('P10-01 mark-all-read clears a badge whose unread rows are off-page', () {
    final c = NotificationController();
    // Page of 50 already read; server says 7 more unread beyond the page.
    c.notifications.assignAll([for (var i = 0; i < 50; i++) row('n$i', read: true)]);
    c.unreadCount.value = 7;
    c.markAllAsRead();
    expect(c.unreadCount.value, 0,
        reason: 'mark-all-read returned early; badge stuck and no read-all POST');
  });

  test('P10-02 marking one read decrements the server badge, not recounts the page', () {
    final c = NotificationController();
    c.notifications.assignAll([for (var i = 0; i < 50; i++) row('n$i')]);
    c.unreadCount.value = 80; // server unread_count: 30 more beyond this page
    c.markAsRead('n0');
    expect(c.unreadCount.value, 79,
        reason: 'badge recounted from the page only');
  });
}
