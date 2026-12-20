// P1-04: a transient 409 on accept ("being offered to another driver right
// now") permanently declines the ride for this driver.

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

  test('transient 409 on accept must not POST /decline', () async {
    final wire = Wire();
    await withServer(wire, (r) async {
      final p = r.url.path;
      if (p.endsWith('/available')) return json([ride('ride-1', 'requested')]);
      if (p.endsWith('/ride-1/accept')) {
        return json({
          'detail': 'This ride is being offered to another driver right now.'
        }, 409);
      }
      if (p.endsWith('/ride-1/decline')) {
        return json({'ok': true, 'status': 'declined'});
      }
      if (p.endsWith('/activities')) return json({'items': []});
      return json({'detail': 'nope'}, 404);
    }, () async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      final booking = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      await booking.fetchAvailableRides();
      final ok = await booking.acceptAvailableRide('ride-1', vehicleId: 'v-1');
      expect(ok, isFalse);
      await pumpEventQueue(times: 20);
    });
    final declines = wire.requests
        .where((r) => r.url.path.endsWith('/ride-1/decline'))
        .length;
    expect(declines, 0,
        reason: 'decline adds the driver to declined_driver_ids for good');
  });
}
