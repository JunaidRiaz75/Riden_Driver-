// The `ride_cancelled` socket frame closes the ride at once (it used to only
// nudge the 5 s status poll), worded by cancelled_by / no_show / reason, and
// stops ARSB telemetry like the poll path. The poll path reads cancelled_by
// too. A frame for another ride, or the driver's own cancel, changes nothing.
// `waiting_fee_started` shows the server's rate for the ride at the pickup.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Wire wire;

  /// What GET /driver-rides/ride-1/live says.
  late Map<String, Object?> live;

  FutureOr<http.Response> respond(http.Request r) {
    final path = r.url.path;
    if (path.endsWith('/driver-rides/ride-1/live')) return json({'ride': live});
    if (path.endsWith('/driver-rides/activities')) {
      return json({
        'items': r.url.queryParameters['filter'] == 'active'
            ? [
                {'id': 'ride-1', 'status': 'driver_arrived'},
              ]
            : <Object>[],
      });
    }
    return json({'detail': 'nope'}, 404);
  }

  setUp(() {
    Rig().install();
    wire = Wire();
    live = {'id': 'ride-1', 'status': 'driver_arrived'};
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
    FCMService.tokenReader = null;
    FCMService.tokenDeleter = null;
  });

  /// Signed in, with ride-1 live at the pickup and supervised.
  Future<BookingController> bootOnRide() async {
    Get.put(AuthController());
    await Get.find<AuthController>().ready;
    final booking = Get.put(BookingController());
    await pumpEventQueue(times: 40);
    await booking.fetchActiveBooking();
    booking.startCancellationWatcher('ride-1');
    await pumpEventQueue(times: 40);
    expect(booking.currentBooking?.stringId, 'ride-1');
    expect(ArsbTelemetryService.I.active, isTrue);
    return booking;
  }

  String livePath() => '/driver-rides/ride-1/live';
  int liveCalls() =>
      wire.requests.where((r) => r.url.path.endsWith(livePath())).length;

  Map<String, dynamic> frame(Map<String, dynamic> extra) => {
        'event': 'ride_cancelled',
        'ride_id': 'ride-1',
        'status': 'cancelled',
        'no_show': false,
        'reason': null,
        ...extra,
      };

  group('ride_cancelled frame', () {
    final cases = <String, (Map<String, dynamic>, String, String)>{
      'passenger': (
        {'cancelled_by': 'passenger'},
        'Ride Cancelled',
        'The passenger cancelled this ride.',
      ),
      'system / stale': (
        {'cancelled_by': 'system', 'reason': 'stale'},
        'Ride Cancelled',
        'Ride cancelled by Riden: it was no longer active.',
      ),
      'system': (
        {'cancelled_by': 'system'},
        'Ride Cancelled',
        'Ride cancelled by Riden.',
      ),
      'no-show': (
        {'cancelled_by': 'system', 'no_show': true, 'reason': 'no_show'},
        'Marked as no-show',
        'This ride was closed as a passenger no-show.',
      ),
    };
    for (final c in cases.entries) {
      test('closes the ride now, without a poll (${c.key})', () async {
        late BookingController booking;
        await withServer(wire, respond, () async {
          booking = await bootOnRide();
          final before = liveCalls();
          DriverSocketService.I.handleFrameForTest(frame(c.value.$1));
          // Synchronous: no request in between.
          expect(booking.currentBooking, isNull);
          expect(booking.cancelledRideAlert.value, 'ride-1');
          expect(booking.cancelledRideTitle, c.value.$2);
          expect(booking.cancelledRideMessage, c.value.$3);
          await pumpEventQueue(times: 40);
          expect(liveCalls(), before, reason: 'the frame is enough');
          expect(ArsbTelemetryService.I.active, isFalse);
        });
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('active_ride_id'), isNull);
      });
    }

    test('a second notice (poll after frame) does not alert twice', () async {
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        DriverSocketService.I
            .handleFrameForTest(frame({'cancelled_by': 'passenger'}));
        booking.cancelledRideAlert.value = null; // the UI consumed it
        live = {'id': 'ride-1', 'status': 'cancelled', 'cancelled_by': 'passenger'};
        DriverSocketService.I
            .handleFrameForTest(frame({'cancelled_by': 'passenger'}));
        booking.pokeCancellationWatcher();
        await pumpEventQueue(times: 40);
        expect(booking.cancelledRideAlert.value, isNull);
      });
    });

    test('a frame for another ride leaves this one alone', () async {
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        DriverSocketService.I.handleFrameForTest(
            frame({'ride_id': 'ride-2', 'cancelled_by': 'passenger'}));
        await pumpEventQueue(times: 40);
        expect(booking.currentBooking?.stringId, 'ride-1');
        expect(booking.cancelledRideAlert.value, isNull);
        expect(ArsbTelemetryService.I.active, isTrue);
      });
    });

    test("cancelled_by driver (the driver's own action) only re-checks", () async {
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        final before = liveCalls();
        DriverSocketService.I
            .handleFrameForTest(frame({'cancelled_by': 'driver'}));
        await pumpEventQueue(times: 40);
        expect(liveCalls(), before + 1, reason: 'nudges the poll instead');
        expect(booking.currentBooking?.stringId, 'ride-1');
      });
    });
  });

  group('the status poll reads cancelled_by too', () {
    final cases = <String, (Map<String, Object?>, String, String)>{
      'system': (
        {'cancelled_by': 'system'},
        'Ride Cancelled',
        'Ride cancelled by Riden.',
      ),
      'no-show': (
        {'cancelled_by': 'system', 'no_show': true},
        'Marked as no-show',
        'This ride was closed as a passenger no-show.',
      ),
      'passenger': (
        {'cancelled_by': 'passenger'},
        'Ride Cancelled',
        'The passenger cancelled this ride.',
      ),
      'an older API (no cancelled_by)': (
        {},
        'Ride Cancelled',
        'The passenger cancelled this ride.',
      ),
    };
    for (final c in cases.entries) {
      test(c.key, () async {
        await withServer(wire, respond, () async {
          final booking = await bootOnRide();
          live = {'id': 'ride-1', 'status': 'cancelled', ...c.value.$1};
          booking.pokeCancellationWatcher();
          await pumpEventQueue(times: 40);
          expect(booking.currentBooking, isNull);
          expect(booking.cancelledRideAlert.value, 'ride-1');
          expect(booking.cancelledRideTitle, c.value.$2);
          expect(booking.cancelledRideMessage, c.value.$3);
          expect(ArsbTelemetryService.I.active, isFalse);
        });
      });
    }
  });

  group('waiting_fee_started', () {
    test('says paid waiting started for the ride at the pickup', () async {
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        DriverSocketService.I.handleFrameForTest({
          'event': 'waiting_fee_started',
          'ride_id': 'ride-1',
          'paid_wait': true,
          'currency': 'cad',
        });
        expect(booking.waitingFeeNotice.value?.label, 'Paid waiting started');
        // Cleared with the ride.
        DriverSocketService.I
            .handleFrameForTest(frame({'cancelled_by': 'passenger'}));
        expect(booking.waitingFeeNotice.value, isNull);
      });
    });

    test("an older server's rider rate is never shown", () async {
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        DriverSocketService.I.handleFrameForTest({
          'event': 'waiting_fee_started',
          'ride_id': 'ride-1',
          'waiting_per_minute': 0.5,
          'currency': 'CAD',
        });
        final label = booking.waitingFeeNotice.value?.label;
        expect(label, 'Paid waiting started');
        expect(label, isNot(contains('0.50')));
      });
    });

    test('another ride, or a zero rate, shows nothing', () async {
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        for (final f in [
          {'ride_id': 'ride-2', 'waiting_per_minute': 0.5, 'currency': 'CAD'},
          {'ride_id': 'ride-1', 'waiting_per_minute': 0.0, 'currency': 'CAD'},
          {'ride_id': 'ride-1'},
        ]) {
          DriverSocketService.I
              .handleFrameForTest({'event': 'waiting_fee_started', ...f});
        }
        expect(booking.waitingFeeNotice.value, isNull);
      });
    });
  });
}
