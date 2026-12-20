// The trip check on Start and Drop Off, through the real BookingController and
// a scripted server: a question is shown only when the server asks, "yes"
// repeats the request as confirmed, "no" leaves the ride where it was, and the
// car never sends the header so it can't be questioned.

import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/no_show.dart';
import 'package:riden_driver_app/models/trip_check.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/offline_layer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/arsb_fakes.dart';
import '../support/device_harness.dart';

const _question = {
  'detail': {
    'code': tripCheckConfirmCode,
    'action': 'complete',
    'title': 'End this trip here?',
    'message': "You're about 6.2 km from the drop-off.",
    'back_label': 'Keep driving',
    'confirm_label': 'End trip',
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Wire wire;
  late Map<String, dynamic> live;
  late List<TripCheckQuestion> asked;
  late bool answer;

  http.Response reply(Object body, [int status = 200]) => json(body, status);

  http.Response action(http.Request r) =>
      r.headers[tripCheckHeader] == tripCheckCanAsk
      ? reply(_question, 409)
      : reply({...live, 'status': 'completed'});

  FutureOr<http.Response> respond(http.Request r) {
    final path = r.url.path;
    if (r.method == 'POST' &&
        (path.endsWith('/start') ||
            path.endsWith('/complete') ||
            path.endsWith('/no-show'))) {
      return action(r);
    }
    if (path.endsWith('/driver-rides/ride-1/live')) return reply({'ride': live});
    if (path.endsWith('/driver-rides/activities')) {
      return reply({
        'items': r.url.queryParameters['filter'] == 'active'
            ? [live]
            : <Object>[],
      });
    }
    if (path.endsWith('/driver-rides/available')) return reply(<Object>[]);
    return reply({'detail': 'Not Found'}, 404);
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
    live = {
      'id': 'ride-1',
      'status': 'started',
      'pickup_lat': 49.27,
      'pickup_lng': -123.10,
      'dropoff_lat': 49.30,
      'dropoff_lng': -123.14,
      'pickup_address': '1 Pickup Rd, Vancouver',
      'dropoff_address': '9 Drop St, Vancouver',
      'estimated_fare': 24.5,
      'currency': 'CAD',
      'pickup_pin_required': false,
    };
    asked = [];
    answer = true;
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'refresh_token': 'refresh-1',
      'user_id': 'driver-1',
    });
    Get.reset();
    OfflineLayer.resetForTests();
    OfflineActionQueue.I.clear();
    FeatureFlags.offlineActionQueue = true;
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
    booking.tripCheckPrompt = (question) async {
      asked.add(question);
      return answer;
    };
    return booking;
  }

  Future<T> onWire<T>(Future<T> Function() run) =>
      withServer(wire, respond, run);

  List<String?> sent(String path) => [
    for (final r in wire.to('POST /driver-rides/ride-1/$path'))
      r.headers[tripCheckHeader],
  ];

  test('Yes repeats the drop-off as confirmed', () async {
    await onWire(() async {
      final b = await boot();
      expect(await b.completeRideFastApi('ride-1'), isTrue);
      expect(asked.single.confirmLabel, 'End trip');
      expect(sent('complete'), [tripCheckCanAsk, tripCheckConfirmed]);
    });
  });

  test('No keeps the ride and does not repeat the request', () async {
    answer = false;
    await onWire(() async {
      final b = await boot();
      expect(await b.completeRideFastApi('ride-1'), isFalse);
      expect(sent('complete'), [tripCheckCanAsk]);
      expect(OfflineActionQueue.I.isEmpty, isTrue);
    });
  });

  test('The car sends no header, so it is never questioned', () async {
    await onWire(() async {
      final b = await boot();
      expect(await b.completeRideFastApi('ride-1', canAsk: false), isTrue);
      expect(asked, isEmpty);
      expect(sent('complete'), [null]);
    });
  });

  test('No on Start stays at the pickup without an error', () async {
    answer = false;
    live['status'] = 'driver_arrived';
    await onWire(() async {
      final b = await boot();
      expect(await b.startRide('ride-1'), isFalse);
      expect(asked, hasLength(1));
      expect(sent('start'), [tripCheckCanAsk]);
    });
  });

  test('Keep waiting on a no-show reports nothing', () async {
    answer = false;
    live['status'] = 'driver_arrived';
    await onWire(() async {
      final b = await boot();
      final outcome = await b.reportNoShow('ride-1');
      expect(outcome.result, NoShowResult.kept);
      expect(sent('no-show'), [tripCheckCanAsk]);
    });
  });

  test('A body that is not a question is not treated as one', () {
    expect(TripCheckQuestion.fromBody('{"detail":"nope"}'), isNull);
    expect(TripCheckQuestion.fromBody('not json'), isNull);
    expect(TripCheckQuestion.fromBody(jsonEncode(_question)), isNotNull);
  });
}
