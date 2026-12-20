// A push the router handles itself (a tip, a call, a passenger SOS...) still
// creates a row in the bell's feed. The foreground handler used to return
// right after the router and skip the refresh, so the row only appeared on the
// next poll.

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/services/fcm_service.dart';

class _CountingBell extends NotificationController {
  int syncs = 0;

  // The real onInit fetches the feed; this one only counts refreshes.
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  Future<void> syncFromServer({int limit = NotificationController.pageLimit}) async {
    syncs++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late _CountingBell bell;

  setUp(() {
    Get.reset();
    bell = Get.put<NotificationController>(_CountingBell()) as _CountingBell;
  });

  tearDown(Get.reset);

  test('a router-handled passenger-SOS push refreshes the bell', () {
    FCMService.onForegroundMessage(RemoteMessage(
      data: {'type': 'passenger_sos_driver_alert', 'ride_id': 'bell-2'},
    ));
    expect(bell.syncs, 1);
  });

  test('a data-only push nobody handles does not refresh', () {
    FCMService.onForegroundMessage(const RemoteMessage(data: {'x': 'y'}));
    expect(bell.syncs, 0);
  });
}
