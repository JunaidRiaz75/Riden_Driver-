// Phase 1 items 2 and 3 through the real BookingController and a scripted
// server: taps made while offline are saved (and the screen carries on), then
// replayed in order on reconnect, never twice; flag off changes nothing; the
// auto-arrive POST sends the contract's body.

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/auto_arrive.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/offline_layer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/arsb_fakes.dart';
import '../support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Wire wire;
  late Map<String, dynamic> live;
  late Map<String, http.Response Function(http.Request)> routes;
  late bool serverDown;

  Map<String, dynamic> ride(String status) => {
    'id': 'ride-1',
    'status': status,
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
    if (serverDown) throw http.ClientException('no route to host');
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
    if (r.url.path.endsWith('/driver-rides/available')) return json(<Object>[]);
    return json({'detail': 'Not Found'}, 404);
  }

  List<String> posts() => wire.requests
      .where((r) => r.method == 'POST')
      .map((r) => r.url.path.split('/').last)
      .toList();

  setUp(() async {
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
    Rig().install();
    wire = Wire();
    live = ride('driver_assigned');
    routes = {};
    serverDown = false;
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'refresh_token': 'refresh-1',
      'user_id': 'driver-1',
    });
    Get.reset();
    OfflineLayer.resetForTests();
    OfflineActionQueue.I.clear();
  });

  tearDown(() async {
    FeatureFlags.resetForTests();
    Get.delete<BookingController>(force: true);
    Get.delete<AuthController>(force: true);
    await ArsbTelemetryService.I.stop();
    uninstallArsbSeams();
    OfflineActionQueue.I.clear();
    await ConnectionMonitor.I.onTransport([ConnectivityResult.wifi]);
  });

  Future<BookingController> boot() async {
    Get.put(AuthController());
    await Get.find<AuthController>().ready;
    final booking = Get.put(BookingController());
    await pumpEventQueue(times: 40);
    await booking.fetchActiveBooking();
    await pumpEventQueue(times: 20);
    return booking;
  }

  group('flag off (today)', () {
    test('offline or not, a tap is sent; a dead network is a plain failure',
        () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        await ConnectionMonitor.I.onTransport([ConnectivityResult.none]);
        expect(OfflineLayer.shouldSaveTaps, isFalse);
        routes['POST /driver-rides/ride-1/arrived'] = (_) => json({'ok': 1});
        expect(await b.arrivedRide('ride-1'), isTrue);
        expect(posts(), contains('arrived'));

        serverDown = true;
        expect(await b.arrivedRide('ride-1'), isFalse,
            reason: 'a failed call is a failure, as before');
        expect(OfflineActionQueue.I.isEmpty, isTrue);
      });
    });
  });

  group('flag on', () {
    setUp(() => FeatureFlags.offlineActionQueue = true);

    test('offline: Arrive / Start / Complete are saved, nothing is sent, the '
        'screen carries on', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        await ConnectionMonitor.I.onTransport([ConnectivityResult.none]);
        final before = wire.requests.length;
        expect(await b.arrivedRide('ride-1'), isTrue);
        expect(await b.startRide('ride-1'), isTrue);
        expect(await b.completeRideFastApi('ride-1'), isTrue);
        expect(posts(), isEmpty, reason: 'no ride POST while offline');
        expect(wire.requests.length, before);
        expect(OfflineActionQueue.I.actions.map((a) => a.kind), [
          QueuedKind.arrive,
          QueuedKind.start,
          QueuedKind.complete,
        ]);
        expect(b.lastCompletion.value, isNull);
      });
    });

    test('reconnect replays in order, once each', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        await OfflineActionQueue.I.init();
        await ConnectionMonitor.I.onTransport([ConnectivityResult.none]);
        await b.arrivedRide('ride-1');
        await b.startRide('ride-1');
        await b.completeRideFastApi('ride-1');

        // The server moves as each POST lands.
        routes['POST /driver-rides/ride-1/arrived'] = (_) {
          live = ride('driver_arrived');
          return json({'ok': 1});
        };
        routes['POST /driver-rides/ride-1/start'] = (_) {
          live = ride('started');
          return json({'ok': 1});
        };
        routes['POST /driver-rides/ride-1/complete'] = (_) {
          live = ride('completed');
          return json({'driver_earning': 24.6, 'tip': 5, 'currency': 'CAD'});
        };

        await ConnectionMonitor.I.onTransport([ConnectivityResult.wifi]);
        await pumpEventQueue(times: 60);
        expect(posts(), ['arrived', 'start', 'complete']);
        expect(OfflineActionQueue.I.isEmpty, isTrue);
        expect(OfflineActionQueue.I.lastSentCount, 3);
        expect(b.lastCompletion.value?.net, 24.6,
            reason: 'earnings show once the saved completion lands');
        expect(b.lastCompletion.value?.tip, 5);
      });
    });

    test('idempotent: a step the server already took is not sent again',
        () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        await OfflineActionQueue.I.init();
        await ConnectionMonitor.I.onTransport([ConnectivityResult.none]);
        await b.arrivedRide('ride-1');
        await b.startRide('ride-1');
        await b.completeRideFastApi('ride-1');

        // An earlier attempt had in fact landed: the ride is already DONE.
        live = ride('completed');
        await ConnectionMonitor.I.onTransport([ConnectivityResult.wifi]);
        await pumpEventQueue(times: 60);
        expect(posts(), isEmpty, reason: 'never double-complete');
        expect(OfflineActionQueue.I.isEmpty, isTrue);
      });
    });

    test('idempotent: only the missing steps are sent', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        await OfflineActionQueue.I.init();
        await ConnectionMonitor.I.onTransport([ConnectivityResult.none]);
        await b.arrivedRide('ride-1');
        await b.startRide('ride-1');
        live = ride('driver_arrived'); // the Arrive had already landed
        routes['POST /driver-rides/ride-1/start'] = (_) {
          live = ride('started');
          return json({'ok': 1});
        };
        await ConnectionMonitor.I.onTransport([ConnectivityResult.wifi]);
        await pumpEventQueue(times: 60);
        expect(posts(), ['start']);
      });
    });

    test('a ride cancelled meanwhile drops the saved taps', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        await OfflineActionQueue.I.init();
        await ConnectionMonitor.I.onTransport([ConnectivityResult.none]);
        await b.arrivedRide('ride-1');
        await b.startRide('ride-1');
        live = ride('cancelled');
        await ConnectionMonitor.I.onTransport([ConnectivityResult.wifi]);
        await pumpEventQueue(times: 60);
        expect(posts(), isEmpty);
        expect(OfflineActionQueue.I.isEmpty, isTrue);
      });
    });

    test('the network dies mid-tap (monitor still says online): the tap is '
        'saved, not lost', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        serverDown = true;
        expect(await b.arrivedRide('ride-1'), isTrue);
        expect(OfflineActionQueue.I.actions.single.kind, QueuedKind.arrive);
      });
    });

    test('a server refusal is NOT saved (only a missing network is)',
        () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/arrived'] = (_) =>
            json({'detail': 'Not allowed'}, 400);
        expect(await b.arrivedRide('ride-1'), isFalse);
        expect(OfflineActionQueue.I.isEmpty, isTrue);
      });
    });
  });

  group('arrivedRideAuto (API #269 contract)', () {
    test('sends source=auto with accuracy_m and speed_kmh', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/arrived'] = (_) => json({'ok': 1});
        final r = await b.arrivedRideAuto('ride-1', 5.5, 2.3);
        expect(r.outcome, AutoArriveOutcome.arrived);
        final sent = wire.bodyOf(wire.to('POST /driver-rides/ride-1/arrived').single);
        expect(sent, {'source': 'auto', 'accuracy_m': 5.5, 'speed_kmh': 2.3});
      });
    });

    test('409 AUTO_ARRIVE_DISABLED / REJECTED / an older API', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/arrived'] = (_) => json({
          'detail': {'code': 'AUTO_ARRIVE_DISABLED', 'message': 'off'},
        }, 409);
        expect(
          (await b.arrivedRideAuto('ride-1', 5, 2)).outcome,
          AutoArriveOutcome.disabled,
        );
        routes['POST /driver-rides/ride-1/arrived'] = (_) => json({
          'detail': {'code': 'AUTO_ARRIVE_REJECTED', 'reason': 'too_far'},
        }, 409);
        final rej = await b.arrivedRideAuto('ride-1', 5, 2);
        expect(rej.outcome, AutoArriveOutcome.rejected);
        expect(rej.reason, 'too_far');
        routes['POST /driver-rides/ride-1/arrived'] = (_) =>
            json({'detail': 'unprocessable'}, 422);
        expect(
          (await b.arrivedRideAuto('ride-1', 5, 2)).outcome,
          AutoArriveOutcome.unsupported,
        );
      });
    });

    test('a dead network is a failure, never queued', () async {
      FeatureFlags.offlineActionQueue = true;
      await withServer(wire, respond, () async {
        final b = await boot();
        serverDown = true;
        expect(
          (await b.arrivedRideAuto('ride-1', 5, 2)).outcome,
          AutoArriveOutcome.failed,
        );
        expect(OfflineActionQueue.I.isEmpty, isTrue);
      });
    });

    test('a manual tap in flight blocks it (they can never race)', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/arrived'] = (_) => json({'ok': 1});
        // Hold the manual call open at the server.
        final manual = b.arrivedRide('ride-1');
        final auto = await b.arrivedRideAuto('ride-1', 5, 2);
        expect(auto.outcome, AutoArriveOutcome.failed);
        await manual;
      });
    });
  });
}
