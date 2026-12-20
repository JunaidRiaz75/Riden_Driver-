// Call badge carry-over. Was: resume path (startChatNotifications without freshRide): an EMPTY thread at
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

  test('call badge from ride A does not carry into ride B', () async {
    final wire = Wire();
    var ringing = true;
    await withServer(wire, (r) async {
      if (r.url.path.endsWith('/incoming')) {
        return ringing ? json({'id': 'call-1', 'status': 'ringing', 'initiated_by': 'passenger', 'ride_id': 'ride-A'}) : json({}, 404);
      }
      if (r.url.path.endsWith('/activities')) return json({'items': []});
      return json([], 200);
    }, () async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      final booking = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      // Ride A: a call went unanswered (the ringing screen records it as
      // missed via recordMissedIncomingCall, which needs a live booking).
      booking.missedIncomingCallCount.value = 1;
      final duringA = booking.missedIncomingCallCount.value;
      ringing = false;
      booking.clearCompletedRideState(); // ride A completed
      booking.startCallListener(); // ride B accepted
      booking.startChatNotifications('ride-B', freshRide: true);
      final atB = booking.missedIncomingCallCount.value;
      booking.stopCallListener();
      booking.stopChatNotifications();
      expect(duringA, 1, reason: 'control: ringing call counted');
      expect(atB, 0, reason: "ride A's call badge shown on ride B's passenger card");
    });
  });
}
