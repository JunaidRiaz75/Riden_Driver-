// QA 2026-12-16 live sim (L-2): Start Ride whose reply was lost but which
// reached the server later. The phone stayed on the pickup screen with the
// free wait counting, and a second tap was refused with the raw text
// "Cannot change RideStatus.STARTED to RideStatus.STARTED".
// Harness copied from qa1215_start_network_error_test.dart.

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

import '../support/arsb_fakes.dart';
import '../support/device_harness.dart';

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

  Map<String, dynamic> cannotChange() => {
    'detail': 'Cannot change RideStatus.STARTED to RideStatus.STARTED',
  };

  test('retry after a late-landing Start counts as started', () async {
    await withServer(wire, respond, () async {
      live = ride('driver_arrived');
      final b = await boot();
      b.reconcileBudget = const Duration(milliseconds: 500);
      live = ride('started'); // the first tap reached the server late
      routes['POST /driver-rides/ride-1/start'] = (_) =>
          json(cannotChange(), 400);
      expect(await b.startRide('ride-1'), isTrue);
      expect(
        toasts.where((t) => t.startsWith('error')),
        isEmpty,
        reason: 'a refused retry of a step already done showed: $toasts',
      );
    });
  });

  test('a real rejection is still shown', () async {
    await withServer(wire, respond, () async {
      live = ride('driver_arrived');
      final b = await boot();
      b.reconcileBudget = const Duration(milliseconds: 500);
      routes['POST /driver-rides/ride-1/arrived'] = (_) =>
          json({'detail': 'Too far from the pickup.'}, 400);
      live = ride('driver_assigned');
      expect(await b.arrivedRide('ride-1'), isFalse);
      expect(
        toasts.where((t) => t.contains('Too far from the pickup.')),
        isNotEmpty,
        reason: 'the rejection must still reach the driver: $toasts',
      );
    });
  });

  test('watcher reports a ride the server started without this phone',
      () async {
    await withServer(wire, respond, () async {
      live = ride('driver_arrived');
      final b = await boot();
      final seen = <RideStatusAhead?>[];
      final w = ever(b.rideStatusAhead, seen.add);
      b.startCancellationWatcher('ride-1');
      live = ride('started');
      b.pokeCancellationWatcher();
      await pumpEventQueue(times: 40);
      b.stopCancellationWatcher();
      w.dispose();
      expect(seen, [(rideId: 'ride-1', status: 'started')]);
    });
  });

  test('watcher stays quiet after the phone\'s own Start succeeded',
      () async {
    await withServer(wire, respond, () async {
      live = ride('driver_arrived');
      final b = await boot();
      routes['POST /driver-rides/ride-1/start'] = (_) =>
          json(ride('started'));
      expect(await b.startRide('ride-1'), isTrue);
      final seen = <RideStatusAhead?>[];
      final w = ever(b.rideStatusAhead, seen.add);
      b.startCancellationWatcher('ride-1');
      live = ride('started');
      b.pokeCancellationWatcher();
      await pumpEventQueue(times: 40);
      b.stopCancellationWatcher();
      w.dispose();
      expect(seen, isEmpty);
    });
  });
}
