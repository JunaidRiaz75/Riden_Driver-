// P4-02: an earnings_adjusted push that arrived in the foreground and is then
// tapped (same FCM messageId) never opens the ride's record: the foreground
// notice and the tap share one messageId dedupe set.
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/earnings_record_push.dart';
import 'package:riden_driver_app/services/notification_router.dart';

void main() {
  test('foreground push then tap of the same notification opens the record', () {
    EarningsRecordPush.resetForTests();
    final opened = <String>[];
    EarningsRecordPush.openRecord = opened.add;
    EarningsRecordPush.refreshEarnings = () {};
    EarningsRecordPush.notice = (_, _) {};
    final m = RemoteMessage(messageId: 'm1', data: {
      'type': 'earnings_adjusted',
      'ride_id': 'ride1',
      'adjustment_id': 'adj1',
      'amount': '-3.20',
      'currency': 'CAD',
    });
    NotificationRouter.handle(m); // onMessage (foreground banner shown)
    NotificationRouter.handle(m, opened: true); // driver taps that banner
    expect(opened, ['ride1']);
  });
}
