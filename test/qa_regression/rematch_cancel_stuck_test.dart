// P1-05: a successful pre-pickup driver cancel (backend re-matches: 200 with
// status "requested", driver_id null) is treated as a lost race; the ride
// stays on screen.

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

  test('200 rematch cancel clears the ride', () async {
    final wire = Wire();
    var cancelled = false;
    String? err;
    late BookingController booking;
    await withServer(wire, (r) async {
      final p = r.url.path;
      if (p.endsWith('/ride-1/cancel')) {
        cancelled = true;
        // ride_routes.py cancel_ride_driver, rematch branch.
        return json({...ride('ride-1', 'requested'), 'driver_id': null});
      }
      if (p.endsWith('/ride-1/live')) {
        return cancelled
            ? json({'detail': 'Not your ride'}, 403) // ensure_driver
            : json({'ride': ride('ride-1', 'driver_assigned')});
      }
      if (p.endsWith('/activities')) {
        return json({
          'items': !cancelled && r.url.queryParameters['filter'] == 'active'
              ? [ride('ride-1', 'driver_assigned')]
              : <Object>[],
        });
      }
      return json({'detail': 'nope'}, 404);
    }, () async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      booking = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      await booking.fetchActiveBooking();
      expect(booking.currentBooking?.stringId, 'ride-1');
      err = await booking.cancelRide('ride-1', 'Passenger asked');
      await pumpEventQueue(times: 20);
    });
    expect(
      (err, booking.currentBooking?.stringId),
      (null, null),
      reason: 'server accepted the cancel; ride must leave the screen',
    );
  });
}
