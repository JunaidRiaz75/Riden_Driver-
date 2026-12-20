// P10-04: ChatSheet decides "a new message arrived" by list LENGTH. History is
// capped at limit=50 (newest 50, rides/chat_routes.py), so once a ride chat
// has 50 messages the length never grows: an incoming passenger message gets
// no chime/haptic and no scroll-to-bottom. Detection is now by the newest
// message (chat_sheet.dart hasNewerMessage).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/chat/chat_sheet.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/device_harness.dart' show installFakeSecureStorage;

int size = 50;
List<Map<String, Object?>> page(int from) => [
      for (var i = (size + from - 50).clamp(0, 1 << 30); i < size + from; i++)
        {'id': 'm$i', 'sender_id': 'passenger-1', 'text': 'msg $i',
         'created_at': '2026-10-10T10:${(i % 60).toString().padLeft(2, '0')}:00Z'},
    ];

Future<void> scenario(WidgetTester tester, String newest) async {
    installFakeSecureStorage();
    SharedPreferences.setMockInitialValues({'auth_token': 'a.b.c', 'user_id': 'driver-1'});
    var haptics = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics++;
      return null;
    });
    var from = 0;
    await http.runWithClient(() async {
      Get.put(AuthController());
      ScreenUtil.configure(data: const MediaQueryData(size: Size(390, 844)),
          designSize: const Size(390, 844), splitScreenMode: false, minTextAdapt: false);
      await tester.pumpWidget(GetMaterialApp(home: Scaffold(body: ChatSheet(
          rideId: 'ride-1', passengerName: 'P',
          onCallPressed: () {}, onBackPressed: () {}))));
      await tester.pump(const Duration(seconds: 1));
      final before = haptics;
      from = 1; // passenger sends one more; server returns the newest (<=50)
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
      expect(newest, isNotEmpty);
      expect(haptics, greaterThan(before),
          reason: 'new incoming message at the 50-message cap was not announced');
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((r) async {
      if (r.url.path.endsWith('/messages')) {
        return http.Response(jsonEncodeList(page(from)), 200);
      }
      return http.Response('{}', 200);
    }));
  }

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;
  testWidgets('control: 10 -> 11 messages chimes', (t) async {
    size = 10; // m0..m9, then m0..m10 (list grows)
    await scenario(t, 'msg 10');
  });
  testWidgets('a new message at the 50-message cap chimes', (t) async {
    size = 50;
    await scenario(t, 'msg 50');
  });
}

String jsonEncodeList(List<Map<String, Object?>> l) =>
    '[${l.map((m) => '{"id":"${m['id']}","sender_id":"${m['sender_id']}","text":"${m['text']}","created_at":"${m['created_at']}"}').join(',')}]';
