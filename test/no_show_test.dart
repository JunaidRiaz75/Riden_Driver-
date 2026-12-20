// Passenger no-show from the arrived sheet: POST /driver-rides/{id}/no-show.
// The server decides — 404 (NO_SHOW_ENABLED off, today's production) hides
// the link for the session, 409 no_show_too_early counts down from
// seconds_left, success ends the ride locally like the driver's own cancel.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:riden_driver_app/Ride/pickup_details_sheet.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/no_show.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/models/ride_ending.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/arsb_test_app.dart';
import 'support/device_harness.dart';

void main() {
  group('NoShowOutcome.fromResponse', () {
    test('200 is recorded', () {
      expect(NoShowOutcome.fromResponse(200, '{}').result, NoShowResult.recorded);
    });

    test('404 (feature off) is unavailable', () {
      final o = NoShowOutcome.fromResponse(404, '{"detail":"Not Found"}');
      expect(o.result, NoShowResult.unavailable);
      expect(o.message, contains('Cancel ride'));
    });

    test('409 too early carries the wait and the seconds left', () {
      final o = NoShowOutcome.fromResponse(
        409,
        '{"detail":{"code":"no_show_too_early","message":"Please wait 5 minutes at the pickup before reporting a no-show.","wait_minutes":5.0,"seconds_left":161}}',
      );
      expect(o.result, NoShowResult.tooEarly);
      expect(o.secondsLeft, 161);
      expect(o.waitMinutes, 5.0);
      expect(o.message, startsWith('Please wait 5 minutes'));
    });

    test('409 not arrived and a plain 409 conflict', () {
      expect(
        NoShowOutcome.fromResponse(409,
                '{"detail":{"code":"no_show_not_arrived","message":"A no-show can only be reported once you\'ve arrived at the pickup."}}')
            .result,
        NoShowResult.notArrived,
      );
      final c = NoShowOutcome.fromResponse(
          409, '{"detail":"This ride just changed — refresh and try again."}');
      expect(c.result, NoShowResult.conflict);
      expect(c.message, startsWith('This ride just changed'));
    });

    test('200 log_only (step 1): recorded, passenger not charged', () {
      final o = NoShowOutcome.fromResponse(
        200,
        '{"id":"ride-1","status":"cancelled","no_show":true,"no_show_fee_quoted":7.5,"no_show_fee_charged":0.0,"no_show_charge_mode":"log_only","no_show_charge_skipped_reason":"charge_disabled"}',
      );
      expect(o.result, NoShowResult.recorded);
      expect(o.chargeMode, 'log_only');
      expect(o.feeQuoted, 7.5);
      expect(o.feeCharged, 0.0);
      expect(o.chargeSkippedReason, 'charge_disabled');
      expect(o.recordedMessage,
          "No-show recorded. The passenger wasn't charged.");
    });

    test('200 charge (step 2): passenger charged the no-show fee', () {
      final o = NoShowOutcome.fromResponse(
        200,
        '{"id":"ride-1","no_show_fee_quoted":7.5,"no_show_fee_charged":7.5,"no_show_charge_mode":"charge","no_show_charge_skipped_reason":null}',
      );
      expect(o.chargeMode, 'charge');
      expect(o.chargeSkippedReason, isNull);
      expect(o.recordedMessage,
          'No-show recorded. The passenger was charged the no-show fee.');
      // "charge" that collected nothing (a zero quote) isn't "charged".
      expect(
        NoShowOutcome.fromResponse(200,
                '{"no_show_fee_charged":0,"no_show_charge_mode":"charge"}')
            .recordedMessage,
        "No-show recorded. The passenger wasn't charged.",
      );
    });

    test('200 from a server without the two-step fields: the old wording', () {
      final o = NoShowOutcome.fromResponse(200,
          '{"id":"ride-1","status":"cancelled","cancelled_by":"system","no_show":true}');
      expect(o.chargeMode, isNull);
      expect(o.recordedMessage, RideEnding.noShowRecorded.message);
      expect(NoShowOutcome.fromResponse(204, '').recordedMessage,
          RideEnding.noShowRecorded.message);
    });

    test('anything else fails with the server text or a fallback', () {
      expect(NoShowOutcome.fromResponse(500, '<html>').result, NoShowResult.failed);
      expect(NoShowOutcome.fromResponse(403, '{"detail":"Not your ride"}').message,
          'Not your ride');
    });
  });

  group('NoShowGate', () {
    final t0 = DateTime(2026, 10, 9, 12);

    test('available until a 404, then hidden for the session', () {
      final g = NoShowGate();
      expect(g.available, isTrue);
      g.apply('r1', const NoShowOutcome(NoShowResult.unavailable), t0);
      expect(g.available, isFalse);
      g.reset(); // sign-out
      expect(g.available, isTrue);
    });

    test('too early counts down for that ride only', () {
      final g = NoShowGate()
        ..apply('r1', const NoShowOutcome(NoShowResult.tooEarly, secondsLeft: 90), t0);
      expect(g.secondsLeft('r1', t0), 90);
      expect(g.secondsLeft('r1', t0.add(const Duration(seconds: 30))), 60);
      expect(g.secondsLeft('r1', t0.add(const Duration(seconds: 95))), 0);
      expect(g.secondsLeft('r2', t0), 0);
    });

    test('WaitCountdownExposure: only the ride whose countdown is up', () {
      final e = WaitCountdownExposure();
      expect(e.isShowing('r1'), isFalse);
      e.shown('r1');
      expect(e.isShowing('r1'), isTrue);
      expect(e.isShowing('r2'), isFalse);
      expect(e.isShowing(''), isFalse);
      e.hidden('r2'); // another ride's sheet leaving doesn't clear r1
      expect(e.isShowing('r1'), isTrue);
      e.hidden('r1');
      expect(e.isShowing('r1'), isFalse);
      e
        ..shown('r1')
        ..reset();
      expect(e.isShowing('r1'), isFalse);
    });

    test('labels', () {
      expect(NoShowGate.labelFor(0), "Passenger didn't show up?");
      expect(NoShowGate.labelFor(161), 'No-show available in 2:41');
      expect(NoShowGate.labelFor(5), 'No-show available in 0:05');
    });
  });

  group('BookingController.reportNoShow', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    Get.testMode = true;

    late Wire wire;
    late int noShowStatus;
    late String noShowBody;

    FutureOr<http.Response> respond(http.Request r) {
      final path = r.url.path;
      if (path.endsWith('/driver-rides/ride-1/no-show')) {
        return http.Response(noShowBody, noShowStatus,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/driver-rides/ride-1/live')) {
        return json({
          'ride': {'id': 'ride-1', 'status': 'driver_arrived'},
        });
      }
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
      noShowStatus = 404;
      noShowBody = '{"detail":"Not Found"}';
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

    Future<BookingController> bootOnRide() async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      final booking = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      await booking.fetchActiveBooking();
      booking.startCancellationWatcher('ride-1');
      await pumpEventQueue(times: 40);
      expect(booking.currentBooking?.stringId, 'ride-1');
      return booking;
    }

    test('404 (the server has no no-show): hidden, ride untouched', () async {
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        final o = await booking.reportNoShow('ride-1');
        expect(o.result, NoShowResult.unavailable);
        expect(booking.noShowGate.available, isFalse);
        expect(booking.currentBooking?.stringId, 'ride-1');
        expect(ArsbTelemetryService.I.active, isTrue);
      });
      final sent = wire.to('POST /driver-rides/ride-1/no-show');
      expect(sent, hasLength(1));
      expect(sent.single.headers['Authorization'], 'Bearer access.token.value');
    });

    test('409 too early: countdown from seconds_left, ride untouched', () async {
      noShowStatus = 409;
      noShowBody =
          '{"detail":{"code":"no_show_too_early","message":"Please wait 5 minutes at the pickup before reporting a no-show.","wait_minutes":5,"seconds_left":120}}';
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        final o = await booking.reportNoShow('ride-1');
        expect(o.result, NoShowResult.tooEarly);
        expect(booking.noShowGate.available, isTrue);
        final left = booking.noShowGate.secondsLeft('ride-1', DateTime.now());
        expect(left, inInclusiveRange(118, 120));
        expect(booking.currentBooking?.stringId, 'ride-1');
      });
    });

    test('countdown on screen: the body says countdown_shown true', () async {
      noShowStatus = 200;
      noShowBody =
          '{"id":"ride-1","status":"cancelled","no_show":true,"no_show_charge_mode":"charge","no_show_fee_charged":7.5}';
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        final o = await booking.reportNoShow('ride-1', countdownShown: true);
        expect(o.result, NoShowResult.recorded);
        expect(o.recordedMessage,
            'No-show recorded. The passenger was charged the no-show fee.');
      });
      final sent = wire.to('POST /driver-rides/ride-1/no-show').single;
      expect(wire.bodyOf(sent), {'countdown_shown': true});
    });

    test('countdown not on screen: no countdown_shown at all', () async {
      noShowStatus = 200;
      noShowBody =
          '{"id":"ride-1","status":"cancelled","no_show":true,"no_show_charge_mode":"log_only","no_show_fee_charged":0}';
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        final o = await booking.reportNoShow('ride-1');
        expect(o.recordedMessage,
            "No-show recorded. The passenger wasn't charged.");
      });
      final sent = wire.to('POST /driver-rides/ride-1/no-show').single;
      expect(sent.body, isEmpty);
      expect(sent.body, isNot(contains('countdown_shown')));
    });

    test('sign-out forgets which countdown was up', () async {
      await withServer(wire, respond, () async {
        final booking = await bootOnRide();
        booking.waitCountdown.shown('ride-1');
        booking.endSession();
        expect(booking.waitCountdown.isShowing('ride-1'), isFalse);
      });
    });

    test('success: the ride ends here, supervision stops, no cancel alert', () async {
      noShowStatus = 200;
      noShowBody =
          '{"id":"ride-1","status":"cancelled","cancelled_by":"system","no_show":true}';
      late BookingController booking;
      await withServer(wire, respond, () async {
        booking = await bootOnRide();
        final o = await booking.reportNoShow('ride-1');
        expect(o.result, NoShowResult.recorded);
        await pumpEventQueue(times: 40);
        expect(booking.currentBooking, isNull);
        expect(ArsbTelemetryService.I.active, isFalse);
        // The driver did it: home shows "No-show recorded", not the
        // "passenger cancelled" alert.
        expect(booking.cancelledRideAlert.value, isNull);
      });
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('active_ride_id'), isNull);
      expect(RideEnding.noShowRecorded.title, 'No-show recorded');
    });
  });

  group('PickupDetailsSheet no-show link', () {
    arsbTestSetUp();

    final booking = BookingModel.fromJson({
      'id': '66f0c0ffee0000000000abcd',
      'status': 'driver_arrived',
      'currency': 'CAD',
      'pickup_address': '1 Main St',
      'dropoff_address': '2 Side St',
    });

    Future<void> pump(
      WidgetTester tester, {
      String? label,
      bool enabled = true,
      String? fee,
      VoidCallback? onTap,
      WaitCountdownExposure? exposure,
      bool arrived = true,
    }) async {
      useSurface(tester);
      Get.put(TrackingService());
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            PickupDetailsSheet(
              booking: booking,
              onActionPressed: () {},
              onCancelPressed: () {},
              onEarlyDropOff: () {},
              actionButtonText: 'Start Ride',
              arrivedAtPickupTime: arrived ? DateTime.now() : null,
              waitingFeeLabel: fee,
              noShowLabel: label,
              noShowEnabled: enabled,
              onNoShowPressed: onTap,
              waitCountdown: exposure,
            ),
            scaffold: true,
          ),
        ),
      );
      await tester.pump();
    }

    Future<void> settle(WidgetTester tester) async {
      // The sheet auto-collapses after 2 s; let that timer run out.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 400));
      // Some ride widgets animate forever: unmount instead of settling.
      await tester.pumpWidget(const SizedBox());
      Get.delete<TrackingService>(force: true);
    }

    testWidgets('hidden without a label (server has no no-show)', (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('pickup-no-show')), findsNothing);
      expect(find.text('Cancel ride'), findsOneWidget);
      await settle(tester);
    });

    testWidgets('counting down: shown, not tappable', (tester) async {
      var taps = 0;
      await pump(tester,
          label: NoShowGate.labelFor(65), enabled: false, onTap: () => taps++);
      expect(find.text('No-show available in 1:05'), findsOneWidget);
      await tester.tap(find.byKey(const Key('pickup-no-show')));
      expect(taps, 0);
      await settle(tester);
    });

    testWidgets('ready: tappable', (tester) async {
      var taps = 0;
      await pump(tester, label: NoShowGate.labelFor(0), onTap: () => taps++);
      await tester.tap(find.byKey(const Key('pickup-no-show')));
      expect(taps, 1);
      await settle(tester);
    });

    const rideId = '66f0c0ffee0000000000abcd';

    testWidgets('countdown drawn: reported as on screen until it leaves',
        (tester) async {
      final exposure = WaitCountdownExposure();
      await pump(tester, label: NoShowGate.labelFor(0), exposure: exposure);
      expect(find.textContaining('Free wait'), findsOneWidget);
      expect(exposure.isShowing(rideId), isTrue);
      await settle(tester); // the sheet goes away (Start Ride, ride over)
      expect(exposure.isShowing(rideId), isFalse);
    });

    testWidgets('the waiting-fee rate in its place also counts',
        (tester) async {
      final exposure = WaitCountdownExposure();
      await pump(tester,
          fee: 'Waiting fee · CAD 0.50/min', exposure: exposure);
      expect(exposure.isShowing(rideId), isTrue);
      await settle(tester);
    });

    testWidgets('no arrival time (cold resume): no countdown, not reported',
        (tester) async {
      final exposure = WaitCountdownExposure();
      await pump(tester,
          label: NoShowGate.labelFor(0), exposure: exposure, arrived: false);
      expect(find.textContaining('Free wait'), findsNothing);
      expect(exposure.isShowing(rideId), isFalse);
      await settle(tester);
    });

    testWidgets("the server's waiting-fee rate replaces the local countdown",
        (tester) async {
      await pump(tester, fee: 'Waiting fee · CAD 0.50/min');
      expect(find.textContaining('Waiting fee · CAD 0.50/min'), findsOneWidget);
      expect(find.textContaining('Free wait'), findsNothing);
      await settle(tester);
    });
  });
}
