// A ride action whose response is lost (network error) may still have landed
// on the server. The app re-reads the ride and treats the action as done when
// the server already applied it. These tests pin that behaviour: success, a
// miss, the offline shortcut, the end-early message, a failing success
// helper, and the time bound on the re-read.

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
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/offline_layer.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/device_harness.dart';

http.Response lostResponse(http.Request _) =>
    throw http.ClientException('connection reset');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Wire wire;
  late Map<String, dynamic> live;
  late Map<String, http.Response Function(http.Request)> routes;
  late Future<http.Response> Function(http.Request)? liveReply;
  late Future<http.Response> Function(http.Request)? activitiesReply;
  late List<String> toasts; // "kind|title|message"
  late List<String> activity; // "title|type"

  Map<String, dynamic> ride(String status, {Map<String, dynamic>? extra}) => {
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
    ...?extra,
  };

  FutureOr<http.Response> respond(http.Request r) {
    final custom = routes['${r.method} ${r.url.path}'];
    if (custom != null) return custom(r);
    if (r.url.path.endsWith('/driver-rides/ride-1/live')) {
      return liveReply != null ? liveReply!(r) : json({'ride': live});
    }
    if (r.url.path.endsWith('/driver-rides/activities')) {
      if (activitiesReply != null) return activitiesReply!(r);
      return json({
        'items': r.url.queryParameters['filter'] == 'active'
            ? [live]
            : <Object>[],
      });
    }
    if (r.url.path.endsWith('/driver-rides/available')) return json(<Object>[]);
    return json({'detail': 'Not Found'}, 404);
  }

  int liveReads() => wire.to('GET /driver-rides/ride-1/live').length;
  int activityReads() => wire.to('GET /driver-rides/activities').length;
  List<String> errors() => toasts.where((t) => t.startsWith('error|')).toList();
  List<String> successes() =>
      toasts.where((t) => t.startsWith('success|')).toList();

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
    liveReply = null;
    activitiesReply = null;
    toasts = [];
    activity = [];
    RidenSnackbar.debugSink = (k, t, m) => toasts.add('$k|$t|$m');
    AppNotify.debugSink = (t, m, type, key) => activity.add('$t|$type');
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
    RidenSnackbar.debugSink = null;
    AppNotify.debugSink = null;
    FeatureFlags.resetForTests();
    Get.delete<BookingController>(force: true);
    Get.delete<EarningController>(force: true);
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
    toasts.clear();
    activity.clear();
    return booking;
  }

  group('Arrive / Start / Complete', () {
    test('the server already applied it: success, no error, one entry, '
        'not queued', () async {
      FeatureFlags.offlineActionQueue = true;
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/arrived'] = (r) {
          live = ride('driver_arrived');
          return lostResponse(r);
        };
        expect(await b.arrivedRide('ride-1'), isTrue);
        expect(errors(), isEmpty);
        expect(successes(), hasLength(1));
        expect(activity, ['Ride Arrived|ride_status']);
        expect(
          OfflineActionQueue.I.isEmpty,
          isTrue,
          reason: 'a reconciled success must not be saved for replay',
        );
        expect(b.lastRideStatusBody?['status'], 'driver_arrived');
      });
    });

    test('the server did not apply it: the original error path runs', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/arrived'] = lostResponse;
        expect(await b.arrivedRide('ride-1'), isFalse);
        expect(errors(), ['error|Error!|Connection error.']);
        expect(successes(), isEmpty);
        expect(activity, isEmpty);
        expect(liveReads(), greaterThan(0), reason: 'it did re-check');
      });
    });

    test('a miss with the offline queue on still saves the tap', () async {
      FeatureFlags.offlineActionQueue = true;
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/arrived'] = lostResponse;
        expect(await b.arrivedRide('ride-1'), isTrue);
        expect(OfflineActionQueue.I.actions.map((a) => a.kind), [
          QueuedKind.arrive,
        ]);
        expect(errors(), isEmpty, reason: 'the banner speaks, not a toast');
      });
    });

    test('offline: no re-read, the tap is saved at once', () async {
      FeatureFlags.offlineActionQueue = true;
      await withServer(wire, respond, () async {
        final b = await boot();
        final live0 = liveReads();
        final act0 = activityReads();
        routes['POST /driver-rides/ride-1/arrived'] = (r) {
          // The phone loses its network while the request is in flight.
          unawaited(ConnectionMonitor.I.onTransport([ConnectivityResult.none]));
          return lostResponse(r);
        };
        final watch = Stopwatch()..start();
        expect(await b.arrivedRide('ride-1'), isTrue);
        expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
        expect(liveReads(), live0, reason: 'no /live read while offline');
        expect(activityReads(), act0, reason: 'no activities read either');
        expect(OfflineActionQueue.I.actions.map((a) => a.kind), [
          QueuedKind.arrive,
        ]);
      });
    });

    test(
      'a toast that throws after a good response is not a network error',
      () async {
        FeatureFlags.offlineActionQueue = true;
        await withServer(wire, respond, () async {
          final b = await boot();
          RidenSnackbar.debugSink = (k, t, m) {
            toasts.add('$k|$t|$m');
            if (k == 'success') throw StateError('toast failed');
          };
          routes['POST /driver-rides/ride-1/arrived'] = (_) {
            live = ride('driver_arrived');
            return json(live);
          };
          final before = liveReads();
          expect(await b.arrivedRide('ride-1'), isTrue);
          expect(liveReads(), before, reason: 'no reconcile');
          expect(errors(), isEmpty);
          expect(OfflineActionQueue.I.isEmpty, isTrue);
          expect(successes(), hasLength(1), reason: 'one attempt, no repeat');
        });
      },
    );

    test(
      'a toast that throws after a reconciled success is not re-handled',
      () async {
        FeatureFlags.offlineActionQueue = true;
        await withServer(wire, respond, () async {
          final b = await boot();
          RidenSnackbar.debugSink = (k, t, m) {
            toasts.add('$k|$t|$m');
            if (k == 'success') throw StateError('toast failed');
          };
          routes['POST /driver-rides/ride-1/arrived'] = (r) {
            live = ride('driver_arrived');
            return lostResponse(r);
          };
          expect(await b.arrivedRide('ride-1'), isTrue);
          expect(liveReads(), 1, reason: 'exactly one reconcile');
          expect(errors(), isEmpty);
          expect(OfflineActionQueue.I.isEmpty, isTrue);
        });
      },
    );
  });

  group('the re-read is bounded', () {
    Future<http.Response> hang(http.Request _) =>
        Completer<http.Response>().future;

    test(
      'both reads hang: gives up at the budget, original error path',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          b.reconcileBudget = const Duration(milliseconds: 300);
          liveReply = hang;
          activitiesReply = hang;
          routes['POST /driver-rides/ride-1/arrived'] = lostResponse;
          final watch = Stopwatch()..start();
          expect(await b.arrivedRide('ride-1'), isFalse);
          expect(
            watch.elapsed,
            greaterThanOrEqualTo(const Duration(milliseconds: 250)),
          );
          expect(
            watch.elapsed,
            lessThan(const Duration(seconds: 2)),
            reason: 'the unbounded path waits 8 s + 8 s',
          );
          expect(errors(), ['error|Error!|Connection error.']);
        });
      },
    );

    test('the two reads run in parallel: a fast activities answer wins over '
        'a hanging /live', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        b.reconcileBudget = const Duration(seconds: 3);
        liveReply = hang;
        routes['POST /driver-rides/ride-1/arrived'] = (r) {
          live = ride('driver_arrived');
          return lostResponse(r);
        };
        activitiesReply = (_) async => json({
          'items': [live],
        });
        final watch = Stopwatch()..start();
        expect(await b.arrivedRide('ride-1'), isTrue);
        expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
        expect(errors(), isEmpty);
      });
    });

    test('/live fails fast with an error: activities still decides', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        liveReply = (_) async => json({'detail': 'nope'}, 500);
        activitiesReply = (_) async => json({
          'items': [live],
        });
        routes['POST /driver-rides/ride-1/arrived'] = (r) {
          live = ride('driver_arrived');
          return lostResponse(r);
        };
        expect(await b.arrivedRide('ride-1'), isTrue);
        expect(errors(), isEmpty);
      });
    });
  });

  group('End early', () {
    setUp(() => live = ride('started'));

    test('reconciled: neutral message, no earnings parsed from /live, '
        'earnings re-fetched', () async {
      await withServer(wire, respond, () async {
        Get.put(AuthController());
        await Get.find<AuthController>().ready;
        Get.put(EarningController());
        final b = Get.put(BookingController());
        await pumpEventQueue(times: 40);
        await b.fetchActiveBooking();
        await pumpEventQueue(times: 20);
        toasts.clear();
        final earningsBefore = wire.requests
            .where((r) => r.url.path.contains('earnings'))
            .length;
        routes['POST /driver-rides/ride-1/end-early'] = (r) {
          // /live carries a driver_earning that is NOT the early-end fare.
          live = ride('ended_early', extra: {'driver_earning': 99.0});
          return lostResponse(r);
        };
        expect(await b.endRideEarly('ride-1', 'Passenger unwell'), isTrue);
        await pumpEventQueue(times: 20);
        expect(successes(), ['success|Ride Ended|Trip ended']);
        expect(errors(), isEmpty);
        expect(b.lastCompletion.value, isNull);
        final earningsAfter = wire.requests
            .where((r) => r.url.path.contains('earnings'))
            .length;
        expect(earningsAfter, greaterThan(earningsBefore));
      });
    });

    test('a normal response still reads the early-end fare', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/end-early'] = (_) => json({
          'status': 'ended_early',
          'actual_distance_km': 3.2,
          'driver_earning': 8.1,
          'currency': 'CAD',
        });
        expect(await b.endRideEarly('ride-1', 'x'), isTrue);
        expect(successes().single, startsWith('success|Ride Ended|Ride ended'));
        expect(successes().single, contains('3.2 km'));
        expect(b.lastCompletion.value?.net, 8.1);
      });
    });

    test('not applied: Connection error and the ride stays', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/end-early'] = lostResponse;
        expect(await b.endRideEarly('ride-1', 'x'), isFalse);
        expect(errors(), ['error|Error!|Connection error.']);
        expect(b.currentBooking?.stringId, 'ride-1');
      });
    });

    test('offline: no re-read', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        await ConnectionMonitor.I.onTransport([ConnectivityResult.none]);
        final before = liveReads() + activityReads();
        routes['POST /driver-rides/ride-1/end-early'] = lostResponse;
        expect(await b.endRideEarly('ride-1', 'x'), isFalse);
        expect(liveReads() + activityReads(), before);
        expect(errors(), ['error|Error!|Connection error.']);
      });
    });
  });
}
