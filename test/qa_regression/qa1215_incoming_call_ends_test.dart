// QA 2026-12-15 (P5-03): the passenger hangs up (server: call_ended) or the ring window runs out
// (server: call_timeout, call marked MISSED) — both arrive on the driver
// socket. Expected: the driver's ringing screen closes. Actual: both frames
// are "unhandled" and the full-screen ringer stays up indefinitely.
// No network: package:http is mocked; no socket is opened (frames are fed in).
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/chat/incoming_call_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/device_harness.dart' show installFakeSecureStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;
  // 'no frame': the socket is down, so only the local ring limit ends it.
  for (final ev in ['call_ended', 'call_timeout', 'no frame']) {
    testWidgets('ringing screen closes on $ev', (tester) async {
      installFakeSecureStorage();
      SharedPreferences.setMockInitialValues({});
      await http.runWithClient(() async {
        Get.put(AuthController());
        ScreenUtil.configure(
          data: const MediaQueryData(size: Size(390, 844)),
          designSize: const Size(390, 844),
          splitScreenMode: false,
          minTextAdapt: false,
        );
        await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
        Get.to(() => const IncomingCallScreen(callId: 'c1', rideId: 'r1'));
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(find.byType(IncomingCallScreen), findsOneWidget);
        if (ev != 'no frame') {
          DriverSocketService.I.handleFrameForTest({
            'event': ev,
            'call_id': 'c1',
            'ride_id': 'r1',
          });
        }
        final wait = ev == 'no frame' ? 65 : 30;
        for (var i = 0; i < wait; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        final stillRinging = find
            .byType(IncomingCallScreen)
            .evaluate()
            .isNotEmpty;
        expect(
          (stillRinging, IncomingCallScreen.activeCallId),
          (false, null),
          reason: '(ringing screen still up $wait s after $ev?, activeCallId)',
        );
        await tester.pumpWidget(const SizedBox());
      }, () => MockClient((r) async => http.Response(jsonEncode({}), 200)));
      Get.reset();
    });
  }
}
