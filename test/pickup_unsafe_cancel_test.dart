// Part D: the no-fault cancel. "Couldn't stop safely" sends
// `reason_code: "UNSAFE_PICKUP"` next to `reason` on the existing driver
// cancel; every other cancel sends no reason_code, as before.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/pickup_move.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Wire wire;
  final live = <String, dynamic>{
    'id': 'ride-1',
    'status': 'driver_arrived',
    'pickup_lat': 49.8951,
    'pickup_lng': -97.1384,
    'dropoff_lat': 49.88,
    'dropoff_lng': -97.2,
    'pickup_address': 'Portage & Main',
    'dropoff_address': '1485 Portage Ave',
    'currency': 'CAD',
    'pickup_hazards': ['intersection'],
  };

  FutureOr<http.Response> respond(http.Request r) {
    final path = r.url.path;
    if (r.method == 'POST' && path.endsWith('/driver-rides/ride-1/cancel')) {
      return json({'id': 'ride-1', 'status': 'cancelled'});
    }
    if (path.endsWith('/driver-rides/ride-1/live')) return json({'ride': live});
    if (path.endsWith('/driver-rides/activities')) {
      return json({
        'items': r.url.queryParameters['filter'] == 'active'
            ? [live]
            : <Object>[],
      });
    }
    if (path.endsWith('/driver-rides/available')) return json(<Object>[]);
    return json({'detail': 'Not Found'}, 404);
  }

  setUp(() {
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
    Rig().install();
    wire = Wire();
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

  Future<BookingController> boot() async {
    Get.put(AuthController());
    await Get.find<AuthController>().ready;
    final booking = Get.put(BookingController());
    await pumpEventQueue(times: 40);
    await booking.fetchActiveBooking();
    await pumpEventQueue(times: 20);
    expect(booking.currentBooking?.stringId, 'ride-1');
    expect(booking.currentBooking!.pickupStopCheck.hasHazards, isTrue);
    return booking;
  }

  Map<String, dynamic> cancelBody() =>
      jsonDecode(
            wire.requests
                .lastWhere(
                  (r) => r.url.path.endsWith('/driver-rides/ride-1/cancel'),
                )
                .body,
          )
          as Map<String, dynamic>;

  test('UNSAFE_PICKUP goes next to the reason', () async {
    await withServer(wire, respond, () async {
      final b = await boot();
      final err = await b.cancelRide(
        'ride-1',
        unsafePickupCancelReason,
        reasonCode: unsafePickupReasonCode,
      );
      expect(err, isNull);
      expect(cancelBody(), {
        'reason': "Couldn't stop safely",
        'reason_code': 'UNSAFE_PICKUP',
      });
      expect(b.currentBooking, isNull);
    });
  });

  test('an ordinary cancel sends no reason_code', () async {
    await withServer(wire, respond, () async {
      final b = await boot();
      expect(await b.cancelRide('ride-1', 'Passenger asked'), isNull);
      expect(cancelBody(), {'reason': 'Passenger asked'});
    });
  });
}
