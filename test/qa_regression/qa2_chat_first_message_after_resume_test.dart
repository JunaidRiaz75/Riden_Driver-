// Resume path (startChatNotifications without freshRide): an EMPTY thread at
// the baseline poll returns before _chatNotifyInit=true, so the passenger's
// first message is absorbed as "baseline" -> badge stays 0, no TTS/snackbar.
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/arsb_fakes.dart';
import '../support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;
  setUp(() {
    ScreenUtil.configure(data: const MediaQueryData(size: Size(390, 844)),
        designSize: const Size(390, 844), splitScreenMode: false, minTextAdapt: false);
    Rig().install();
    fakeKeychain.clear();
    SharedPreferences.setMockInitialValues({'is_logged_in': true,
      'auth_token': 'access.token.value', 'refresh_token': 'r', 'user_id': 'driver-1'});
    Get.reset();
  });
  tearDown(() async {
    Get.delete<BookingController>(force: true);
    Get.delete<AuthController>(force: true);
    await ArsbTelemetryService.I.stop();
    uninstallArsbSeams();
  });

  test('first passenger message after a mid-ride resume is counted', () async {
    final wire = Wire();
    var msgs = <Map<String, Object?>>[];
    await withServer(wire, (r) async {
      if (r.url.path.endsWith('/messages')) return json(msgs);
      if (r.url.path.endsWith('/activities')) return json({'items': []});
      return json([], 200);
    }, () async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      final booking = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      booking.startChatNotifications('ride-1'); // resume path: freshRide=false
      await pumpEventQueue(times: 40); // baseline poll sees an empty thread
      msgs = [{'id': 'm1', 'sender_id': 'p-1', 'text': 'I am outside',
               'created_at': '2026-10-17T10:00:00Z'}];
      booking.refreshChatNotifications(); // ride_message frame / next tick
      await pumpEventQueue(times: 40);
      final unread = booking.unreadMessageCount.value;
      booking.stopChatNotifications();
      expect(unread, 1, reason: 'first passenger message silently absorbed into baseline');
    });
  });

  test('control: baseline of 1 message, then a 2nd is counted', () async {
    final wire = Wire();
    var msgs = <Map<String, Object?>>[{'id': 'm0', 'sender_id': 'p-1', 'text': 'hi', 'created_at': '2026-10-17T09:59:00Z'}];
    await withServer(wire, (r) async {
      if (r.url.path.endsWith('/messages')) return json(msgs);
      if (r.url.path.endsWith('/activities')) return json({'items': []});
      return json([], 200);
    }, () async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      final booking = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      booking.startChatNotifications('ride-1');
      await pumpEventQueue(times: 40);
      msgs = [...msgs, {'id': 'm1', 'sender_id': 'p-1', 'text': 'I am outside', 'created_at': '2026-10-17T10:00:00Z'}];
      booking.refreshChatNotifications();
      await pumpEventQueue(times: 40);
      final unread = booking.unreadMessageCount.value;
      booking.stopChatNotifications();
      expect(unread, 1);
    });
  });
}
