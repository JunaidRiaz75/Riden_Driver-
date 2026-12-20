// P1-02: a ride_message socket frame (refreshChatNotifications) wipes the
// unread chat badge the driver has not read yet.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/arsb_fakes.dart';
import '../support/arsb_test_app.dart';
import '../support/device_harness.dart';

Map<String, Object?> ride(String id, String status) => {
  'id': id,
  'passenger_id': 'p-1',
  'status': status,
  'pickup_address': 'A',
  'pickup_lat': 49.28,
  'pickup_lng': -123.12,
  'dropoff_address': 'B',
  'dropoff_lat': 49.26,
  'dropoff_lng': -123.10,
  'estimated_distance_km': 3.0,
  'estimated_duration_min': 9.0,
  'vehicle_category': 'standard',
  'created_at': '2026-10-10T00:00:00Z',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  setUp(() {
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
    Rig().install();
    fakeKeychain.clear();
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'refresh_token': 'refresh-1',
      'user_id': 'driver-1',
    });
    Get.reset();
  });

  tearDown(() async {
    Get.delete<BookingController>(force: true);
    Get.delete<AuthController>(force: true);
    await ArsbTelemetryService.I.stop();
    uninstallArsbSeams();
  });

  test('refreshChatNotifications keeps the unread count', () async {
    final wire = Wire();
    late BookingController booking;
    await withServer(
      wire,
      (r) async {
        if (r.url.path.endsWith('/activities')) return json({'items': []});
        return json([], 200);
      },
      () async {
        Get.put(AuthController());
        await Get.find<AuthController>().ready;
        booking = Get.put(BookingController());
        await pumpEventQueue(times: 40);
        booking.rxCurrentBooking.value = BookingModel.fromJson(
          ride('ride-1', 'driver_assigned'),
        );
        booking.startChatNotifications('ride-1');
        // Two passenger messages already counted by the poll, not yet read.
        booking.unreadMessageCount.value = 2;
        // A `ride_message` frame arrives (driver_socket_service.dart:219).
        booking.refreshChatNotifications();
        final after = booking.unreadMessageCount.value;
        booking.stopChatNotifications();
        expect(after, 2, reason: 'unread badge wiped by a socket nudge');
      },
    );
  });

  test('missed incoming calls are ride-scoped and clear when opened', () async {
    final wire = Wire();
    await withServer(
      wire,
      (r) async {
        if (r.url.path.endsWith('/activities')) return json({'items': []});
        return json([], 200);
      },
      () async {
        Get.put(AuthController());
        await Get.find<AuthController>().ready;
        final booking = Get.put(BookingController());
        await pumpEventQueue(times: 40);
        booking.rxCurrentBooking.value = BookingModel.fromJson(
          ride('ride-1', 'driver_assigned'),
        );

        booking.recordMissedIncomingCall('ride-other', 'call-1');
        expect(booking.missedIncomingCallCount.value, 0);
        booking.recordMissedIncomingCall('ride-1', 'call-1');
        booking.recordMissedIncomingCall('ride-1', 'call-1');
        booking.recordMissedIncomingCall('ride-1', 'call-2');
        expect(booking.missedIncomingCallCount.value, 2);

        booking.markMissedCallsRead();
        expect(booking.missedIncomingCallCount.value, 0);
      },
    );
  });

  testWidgets('ride card shows missed-call count on the call icon', (
    tester,
  ) async {
    await tester.pumpWidget(
      arsbTestApp(
        RidePassengerCard(
          booking: BookingModel.fromJson(ride('ride-1', 'driver_assigned')),
          accent: Colors.blue,
          onChat: () {},
          onCall: () {},
          missedCalls: 3,
        ),
      ),
    );

    expect(find.byIcon(Icons.call_rounded), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });
}
