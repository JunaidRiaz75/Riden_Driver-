// K0-3 (atomic ride state): a ride action that loses a race answers
// 409 {"detail": {"code": "RIDE_STATE_CHANGED", "message": ...}}. The app
// must never show that map raw: it tells the driver the ride changed and
// re-reads the ride at once instead of leaving the stale screen up. Old
// plain-string 409s keep their own text and trigger no re-read.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/no_show.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/utils/api_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/device_harness.dart';

const _raced = {
  'detail': {
    'code': 'RIDE_STATE_CHANGED',
    'message': 'This ride just changed. Refresh and try again.',
  },
};

void main() {
  group('ApiError', () {
    test('a {code, message} detail gives its message and code', () {
      final e = ApiError.fromBody(
        '{"detail":{"code":"RIDE_STATE_CHANGED","message":"Changed."}}',
        'f',
      );
      expect(e.code, rideStateChangedCode);
      expect(e.message, 'Changed.');
      expect(e.isRideStateChanged, isTrue);
    });

    test('a plain-string detail is used as is (older routes)', () {
      final e = ApiError.fromBody('{"detail":"Ride already completed"}', 'f');
      expect(e.message, 'Ride already completed');
      expect(e.code, '');
      expect(e.isRideStateChanged, isFalse);
    });

    test('a pydantic list gives the first msg without the prefix', () {
      expect(
        apiErrorMessage(
          '{"detail":[{"loc":["body","reason"],"msg":"Value error, Too short",'
              '"type":"value_error"}]}',
          'f',
        ),
        'Too short',
      );
    });

    test('a top-level message is used when there is no detail', () {
      expect(apiErrorMessage('{"message":"Nope"}', 'f'), 'Nope');
    });

    test('never shows a raw map or list; unreadable bodies fall back', () {
      expect(
        apiErrorMessage('{"detail":{"code":"X"}}', 'fallback'),
        'fallback',
      );
      expect(
        apiErrorMessage('{"detail":{"code":"X","message":"  "}}', 'fb'),
        'fb',
      );
      expect(apiErrorMessage('{"detail":[]}', 'fb'), 'fb');
      expect(apiErrorMessage('{"detail":"   "}', 'fb'), 'fb');
      expect(apiErrorMessage('<html>502</html>', 'fb'), 'fb');
      expect(apiErrorMessage('[]', 'fb'), 'fb');
      expect(apiErrorMessage('', 'fb'), 'fb');
      expect(apiErrorCode('{"detail":{"code":"X"}}'), 'X');
      expect(apiErrorCode('{"detail":"X"}'), '');
    });

    test('rideAction words a lost race for the driver', () {
      final e = ApiError.rideAction(
        '{"detail":{"code":"RIDE_STATE_CHANGED","message":"Server words"}}',
        'f',
      );
      expect(e.message, rideStateChangedMessage);
      expect(e.message, 'This ride just changed — refreshing.');
      expect(
        ApiError.rideAction('{"detail":"Ride is not started"}', 'f').message,
        'Ride is not started',
      );
    });

    test('a no-show 409 RIDE_STATE_CHANGED reads as a conflict', () {
      final o = NoShowOutcome.fromResponse(
        409,
        '{"detail":{"code":"RIDE_STATE_CHANGED","message":"x"}}',
      );
      expect(o.result, NoShowResult.conflict);
      expect(o.message, rideStateChangedMessage);
    });
  });

  group('ride actions on RIDE_STATE_CHANGED', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    Get.testMode = true;

    late Wire wire;
    late Map<String, dynamic> live;
    late Map<String, http.Response Function(http.Request)> routes;

    Map<String, dynamic> ride({
      String status = 'driver_arrived',
      String? cancelledBy,
    }) => {
      'id': 'ride-1',
      'status': status,
      'cancelled_by': ?cancelledBy,
      'pickup_lat': 49.27,
      'pickup_lng': -123.10,
      'dropoff_lat': 49.30,
      'dropoff_lng': -123.14,
      'pickup_address': '1 Pickup Rd, Vancouver',
      'dropoff_address': '9 Drop St, Vancouver',
      'estimated_fare': 24.5,
      'currency': 'CAD',
    };

    FutureOr<http.Response> respond(http.Request r) {
      final custom = routes['${r.method} ${r.url.path}'];
      if (custom != null) return custom(r);
      if (r.url.path.endsWith('/driver-rides/ride-1/live')) {
        return json({'ride': live});
      }
      if (r.url.path.endsWith('/driver-rides/activities')) {
        return json({
          'items': r.url.queryParameters['filter'] == 'active'
              ? [live]
              : <Object>[],
        });
      }
      if (r.url.path.endsWith('/driver-rides/available')) {
        return json(<Object>[]);
      }
      return json({'detail': 'Not Found'}, 404);
    }

    int liveReads() => wire.requests
        .where((r) => r.url.path.endsWith('/driver-rides/ride-1/live'))
        .length;

    setUp(() {
      ScreenUtil.configure(
        data: const MediaQueryData(size: Size(390, 844)),
        designSize: const Size(390, 844),
        splitScreenMode: false,
        minTextAdapt: false,
      );
      Rig().install();
      wire = Wire();
      live = ride();
      routes = {};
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

    Future<BookingController> bootOnRide() async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      final booking = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      await booking.fetchActiveBooking();
      await pumpEventQueue(times: 20);
      expect(booking.currentBooking?.stringId, 'ride-1');
      return booking;
    }

    test(
      'Arrive lost to a passenger cancel: re-reads and closes the ride',
      () async {
        await withServer(wire, respond, () async {
          final b = await bootOnRide();
          routes['POST /driver-rides/ride-1/arrived'] = (_) {
            // The passenger's cancel landed between the server's read and
            // its write.
            live = ride(status: 'cancelled', cancelledBy: 'passenger');
            return json(_raced, 409);
          };
          final before = liveReads();
          expect(await b.arrivedRide('ride-1'), isFalse);
          await pumpEventQueue(times: 20);
          expect(liveReads(), greaterThan(before), reason: 'ride re-read');
          expect(b.currentBooking, isNull, reason: 'stale ride closed');
          expect(b.cancelledRideAlert.value, 'ride-1');
        });
      },
    );

    test(
      'Drop Off lost to another move: the screen shows the server status',
      () async {
        live = ride(status: 'started');
        await withServer(wire, respond, () async {
          final b = await bootOnRide();
          routes['POST /driver-rides/ride-1/complete'] = (_) {
            live = ride(status: 'driver_arrived');
            return json(_raced, 409);
          };
          expect(await b.completeRideFastApi('ride-1'), isFalse);
          await pumpEventQueue(times: 20);
          expect(b.currentBooking?.status, 'driver_arrived');
          expect(b.cancelledRideAlert.value, isNull);
        });
      },
    );

    test('cancel: RIDE_STATE_CHANGED is worded and re-reads', () async {
      await withServer(wire, respond, () async {
        final b = await bootOnRide();
        routes['POST /driver-rides/ride-1/cancel'] = (_) => json(_raced, 409);
        final before = liveReads();
        final err = await b.cancelRide('ride-1', 'Passenger asked');
        expect(err, rideStateChangedMessage);
        expect(liveReads(), greaterThan(before));
      });
    });

    test(
      'cancel: an old plain-string 409 keeps its text, no re-read',
      () async {
        await withServer(wire, respond, () async {
          final b = await bootOnRide();
          routes['POST /driver-rides/ride-1/cancel'] = (_) =>
              json({'detail': 'Cannot cancel a completed ride'}, 409);
          final before = liveReads();
          final err = await b.cancelRide('ride-1', 'Passenger asked');
          expect(err, 'Cannot cancel a completed ride');
          expect(liveReads(), before);
          expect(b.currentBooking?.stringId, 'ride-1');
        });
      },
    );
  });
}
