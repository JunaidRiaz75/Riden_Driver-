// P1-01: an /available poll already in flight when the accept succeeds
// overwrites the accepted ride with a different open request.
import 'dart:async';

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

  test('in-flight /available reply must not replace the accepted ride',
      () async {
    final wire = Wire();
    final gate = Completer<void>();
    var availableCalls = 0;
    late BookingController booking;
    await withServer(wire, (r) async {
      final p = r.url.path;
      if (p.endsWith('/available')) {
        availableCalls++;
        if (availableCalls == 1) return json([ride('ride-1', 'requested')]);
        await gate.future; // slow poll, started before the accept lands
        return json([ride('ride-2', 'requested')]);
      }
      if (p.endsWith('/ride-1/accept')) {
        return json(ride('ride-1', 'driver_assigned'));
      }
      if (p.endsWith('/activities')) return json({'items': []});
      return json({'detail': 'nope'}, 404);
    }, () async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      booking = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      await booking.fetchAvailableRides(); // offer card: ride-1
      expect(booking.currentBooking?.stringId, 'ride-1');
      final poll = booking.fetchAvailableRides(); // in flight
      await pumpEventQueue(times: 5);
      final ok = await booking.acceptAvailableRide('ride-1', vehicleId: 'v-1');
      expect(ok, isTrue);
      expect(booking.currentBooking?.status, 'driver_assigned');
      gate.complete();
      await poll;
      await pumpEventQueue(times: 20);
    });
    expect(booking.currentBooking?.stringId, 'ride-1',
        reason: 'accepted ride replaced by a stale /available entry');
  });
}
