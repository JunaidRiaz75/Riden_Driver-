// P1-03: a cancellation-watcher read for an ended ride that resolves after
// the driver accepted the next ride tears down the NEW ride.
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

  test('stale watcher read for ride-1 must not clear ride-2', () async {
    final wire = Wire();
    final gate = Completer<void>();
    var ride1Live = ride('ride-1', 'driver_assigned');
    var gated = false;
    late BookingController booking;
    await withServer(wire, (r) async {
      final p = r.url.path;
      if (p.endsWith('/ride-1/live')) {
        if (gated) await gate.future; // slow network on this one read
        return json({'ride': ride1Live});
      }
      if (p.endsWith('/ride-2/live')) {
        return json({'ride': ride('ride-2', 'driver_assigned')});
      }
      if (p.endsWith('/activities')) {
        return json({
          'items': r.url.queryParameters['filter'] == 'active'
              ? [ride('ride-1', 'driver_assigned')]
              : <Object>[],
        });
      }
      if (p.endsWith('/ride-2/accept')) {
        return json(ride('ride-2', 'driver_assigned'));
      }
      return json({'detail': 'nope'}, 404);
    }, () async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      booking = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      await booking.fetchActiveBooking();
      booking.startCancellationWatcher('ride-1');
      expect(booking.currentBooking?.stringId, 'ride-1');
      // A watcher read for ride-1 goes out and hangs.
      gated = true;
      booking.pokeCancellationWatcher();
      await pumpEventQueue(times: 5);
      // The passenger cancels ride-1; the frame closes it at once.
      ride1Live = {...ride('ride-1', 'cancelled'), 'cancelled_by': 'passenger'};
      booking.onRideCancelledFrame({
        'event': 'ride_cancelled',
        'ride_id': 'ride-1',
        'status': 'cancelled',
        'cancelled_by': 'passenger',
      });
      expect(booking.currentBooking, isNull);
      booking.cancelledRideAlert.value = null;
      // The driver accepts the next ride.
      final ok = await booking.acceptAvailableRide('ride-2', vehicleId: 'v-1');
      expect(ok, isTrue);
      await pumpEventQueue(times: 20);
      expect(booking.currentBooking?.stringId, 'ride-2');
      // Now the stale ride-1 read lands.
      gate.complete();
      await pumpEventQueue(times: 40);
    });
    expect(booking.currentBooking?.stringId, 'ride-2',
        reason: 'ride-2 torn down by a stale ride-1 watcher read');
    expect(booking.cancelledRideAlert.value, isNull);
  });
}
