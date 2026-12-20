// QA 2026-12-15 (P1-3): Start Ride with no network answer showed nothing.
// Harness copied from test/ride_action_reconcile_test.dart.
// Start runs its requests silent and only _reportStartFailure speaks; a lost
// response set no error text, so the driver saw no toast (plain and PIN).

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

  group(
    'Start Ride with no answer (offline queue OFF, the shipped default)',
    () {
      test('plain Start: the driver is told the connection failed', () async {
        await withServer(wire, respond, () async {
          live = ride('driver_arrived');
          final b = await boot();
          b.reconcileBudget = const Duration(milliseconds: 200);
          routes['POST /driver-rides/ride-1/start'] = lostResponse;
          expect(await b.startRide('ride-1'), isFalse);
          expect(
            toasts.where((t) => t.contains('Connection')),
            isNotEmpty,
            reason:
                'Start failed on the network and nothing was shown: $toasts',
          );
        });
      });

      test('PIN Start: the driver is told the connection failed', () async {
        await withServer(wire, respond, () async {
          live = ride('driver_arrived', extra: {'pickup_pin_required': true});
          final b = await boot();
          b.reconcileBudget = const Duration(milliseconds: 200);
          var asked = 0;
          b.pickupPinPrompt = ({String? notice}) async =>
              asked++ == 0 ? '1234' : null;
          routes['POST /driver-rides/ride-1/start'] = lostResponse;
          expect(await b.startRide('ride-1'), isFalse);
          expect(
            toasts.where((t) => t.contains('Connection')),
            isNotEmpty,
            reason: 'PIN typed, network failed, nothing shown: $toasts',
          );
        });
      });
    },
  );
}
