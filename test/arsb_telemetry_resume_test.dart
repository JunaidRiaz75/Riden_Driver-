// A ride resumed after the app was killed mid-trip must go back to streaming
// telemetry to the ARSB, and signing out must stop it.
//
// Only the accept / start-ride handlers used to call ArsbTelemetryService.start,
// so a restarted app re-armed the cancellation watcher, chat and call listener
// but sent the supervisor nothing for the rest of the ride; and logout never
// stopped the service, leaving its timer, GPS stream and socket bound to the
// previous driver and ride.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/arsb_telemetry_policy.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/device_harness.dart';

const _rideKey = 'active_ride_id';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Rig rig;
  late Wire wire;

  /// What the fake backend says about ride-1.
  late String liveStatus;

  /// Items GET /driver-rides/activities?filter=active returns.
  late List<Map<String, Object?>> activeItems;

  /// GET /config/client-flags body, or null for a server without it (404).
  Map<String, Object?>? clientFlags;

  FutureOr<http.Response> respond(http.Request r) {
    final path = r.url.path;
    if (path.endsWith('/driver-rides/ride-1/live')) {
      return json({
        'ride': {'id': 'ride-1', 'status': liveStatus},
      });
    }
    if (path.endsWith('/driver-rides/activities')) {
      return json({
        'items': r.url.queryParameters['filter'] == 'active' ? activeItems : <Object>[],
      });
    }
    if (path.endsWith('/config/client-flags') && clientFlags != null) {
      return json(clientFlags);
    }
    if (path.endsWith('/auth/logout') || path.endsWith('/fcm/unregister')) {
      return json({'success': true});
    }
    return json({'detail': 'nope'}, 404);
  }

  setUp(() async {
    rig = Rig()..install();
    wire = Wire();
    liveStatus = 'started';
    activeItems = [];
    clientFlags = null;
    ArsbTelemetryPolicy.I.resetForTests();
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

  /// Both controllers up and settled, as at app start.
  Future<BookingController> boot() async {
    Get.put(AuthController());
    await Get.find<AuthController>().ready;
    final booking = Get.put(BookingController());
    await pumpEventQueue(times: 40);
    return booking;
  }

  Future<void> rememberRide([String id = 'ride-1']) async =>
      (await SharedPreferences.getInstance()).setString(_rideKey, id);

  group('arsb_telemetry_enabled client flag (API FINDINGS #16)', () {
    test('false: a resumed ride opens no telemetry socket', () async {
      await withServer(wire, respond, () async {
        clientFlags = {'arsb_telemetry_enabled': false};
        final booking = await boot();
        await rememberRide();
        await booking.checkMissedCancellation();
        await pumpEventQueue(times: 40);

        expect(ArsbTelemetryService.I.active, isFalse);
        expect(rig.urls, isEmpty);
        expect(rig.liveTimers, 0);
      });
      expect(wire.stray, isEmpty);
    });

    test('true: streams as before', () async {
      await withServer(wire, respond, () async {
        clientFlags = {'arsb_telemetry_enabled': true};
        final booking = await boot();
        await rememberRide();
        await booking.checkMissedCancellation();
        await pumpEventQueue(times: 40);

        expect(ArsbTelemetryService.I.debugRideId, 'ride-1');
        expect(rig.openSockets, 1);
      });
    });

    test('a server without the flag: streams as before', () async {
      await withServer(wire, respond, () async {
        clientFlags = {'behavioral_analytics_enabled': false};
        final booking = await boot();
        await rememberRide();
        await booking.checkMissedCancellation();
        await pumpEventQueue(times: 40);

        expect(ArsbTelemetryService.I.debugRideId, 'ride-1');
      });
    });
  });

  group('checkMissedCancellation (killed app, saved ride)', () {
    for (final status in ['driver_assigned', 'driver_arrived', 'started']) {
      test('a ride still $status is supervised again, with its ride id', () async {
        await withServer(wire, respond, () async {
          liveStatus = status;
          final booking = await boot();
          await rememberRide();
          await booking.checkMissedCancellation();
          await pumpEventQueue(times: 40);

          expect(ArsbTelemetryService.I.debugRideId, 'ride-1');
          expect(rig.urls, hasLength(1));
          expect(rig.urls.single, endsWith('?ride_id=ride-1'));
          expect(rig.openSockets, 1);
          expect(rig.liveTimers, 1);
        });
        expect(wire.stray, isEmpty);
      });
    }

    for (final status in ['completed', 'cancelled', 'ended_early', 'expired']) {
      test('a ride that finished while the app was closed ($status) is not', () async {
        await withServer(wire, respond, () async {
          liveStatus = status;
          final booking = await boot();
          await rememberRide();
          await booking.checkMissedCancellation();
          await pumpEventQueue(times: 40);

          expect(ArsbTelemetryService.I.active, isFalse);
          expect(rig.urls, isEmpty);
          expect(rig.liveTimers, 0);
        });
      });
    }

    test('nothing is started when no ride was saved', () async {
      await withServer(wire, respond, () async {
        final booking = await boot();
        await booking.checkMissedCancellation();
        await pumpEventQueue(times: 40);
        expect(ArsbTelemetryService.I.active, isFalse);
      });
    });
  });

  group('fetchActiveBooking (splash resume)', () {
    test('a live ride the server reports is supervised again', () async {
      await withServer(wire, respond, () async {
        activeItems = [
          {'id': 'ride-1', 'status': 'driver_arrived'},
        ];
        final booking = await boot();
        await booking.fetchActiveBooking();
        await pumpEventQueue(times: 40);

        expect(ArsbTelemetryService.I.debugRideId, 'ride-1');
        expect(rig.openSockets, 1);
        expect(rig.liveTimers, 1);
      });
    });

    test('the saved-ride fallback (activities list briefly empty) is supervised again', () async {
      await withServer(wire, respond, () async {
        final booking = await boot();
        await rememberRide();
        liveStatus = 'started';
        await booking.fetchActiveBooking();
        await pumpEventQueue(times: 40);

        expect(ArsbTelemetryService.I.debugRideId, 'ride-1');
        expect(rig.openSockets, 1);
        expect(rig.liveTimers, 1);
      });
    });

    test('a ride that is not live is not', () async {
      await withServer(wire, respond, () async {
        activeItems = [
          {'id': 'ride-1', 'status': 'completed'},
        ];
        final booking = await boot();
        await booking.fetchActiveBooking();
        await pumpEventQueue(times: 40);
        expect(ArsbTelemetryService.I.active, isFalse);
        expect(rig.liveTimers, 0);
      });
    });

    test('with nothing active and nothing saved, nothing starts', () async {
      await withServer(wire, respond, () async {
        final booking = await boot();
        await booking.fetchActiveBooking();
        await pumpEventQueue(times: 40);
        expect(ArsbTelemetryService.I.active, isFalse);
      });
    });
  });

  group('both resume paths at once (cold start)', () {
    test('still one socket, one timer and one GPS listener', () async {
      await withServer(wire, respond, () async {
        activeItems = [
          {'id': 'ride-1', 'status': 'started'},
        ];
        final booking = await boot();
        await rememberRide();
        await Future.wait([
          booking.checkMissedCancellation(),
          booking.fetchActiveBooking(),
        ]);
        await pumpEventQueue(times: 60);

        expect(ArsbTelemetryService.I.debugRideId, 'ride-1');
        expect(rig.urls, hasLength(1), reason: 'a second connect would be a second session');
        expect(rig.openSockets, 1);
        expect(rig.liveTimers, 1, reason: 'a leaked timer doubles the 1 Hz frames');
        expect(rig.liveGpsListeners, 1);
      });
    });
  });

  group('logout', () {
    test('stops supervision: timer, GPS stream and socket are released', () async {
      await withServer(wire, respond, () async {
        FCMService.tokenReader = () async => 'fcm-token-1';
        FCMService.tokenDeleter = () async {};
        final auth = Get.put(AuthController());
        await auth.ready;
        await ArsbTelemetryService.I.start('ride-1', 'driver-1');
        expect(rig.liveTimers, 1);

        await auth.logout(showSnackbar: false);
        await pumpEventQueue(times: 20);

        expect(ArsbTelemetryService.I.active, isFalse);
        expect(rig.liveTimers, 0);
        expect(rig.liveGpsListeners, 0);
        expect(rig.openSockets, 0);
        expect(auth.isLoggedIn.value, isFalse);
      });
    });

    test('stops supervision even when the server logout fails', () async {
      await withServer(
        wire,
        (r) => r.url.path.endsWith('/auth/logout') ? throw http.ClientException('offline') : respond(r),
        () async {
          FCMService.tokenReader = () async => 'fcm-token-1';
          FCMService.tokenDeleter = () async {};
          final auth = Get.put(AuthController());
          await auth.ready;
          await ArsbTelemetryService.I.start('ride-1', 'driver-1');

          await auth.logout(showSnackbar: false);

          expect(ArsbTelemetryService.I.active, isFalse);
          expect(rig.liveTimers, 0);
          expect(auth.isLoggedIn.value, isFalse);
        },
      );
    });

    test('a forced logout (session expired mid-ride) stops it too', () async {
      await withServer(wire, respond, () async {
        FCMService.tokenReader = () async => 'fcm-token-1';
        FCMService.tokenDeleter = () async {};
        final auth = Get.put(AuthController());
        await auth.ready;
        await ArsbTelemetryService.I.start('ride-1', 'driver-1');
        await auth.logout(showSnackbar: false, preserveActiveRideBreadcrumb: true);
        expect(ArsbTelemetryService.I.active, isFalse);
        expect(rig.liveTimers, 0);
      });
    });
  });
}
