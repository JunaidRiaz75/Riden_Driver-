// Wrong-car swap offer push + pull (gaps contract, Driver app 1):
// - the push goes to the swap offer card with its own data when complete;
// - incomplete pushes and cold starts read GET /driver-rides/swap-offer;
// - resume checks once when a swap push arrived recently;
// - expired offers are ignored; an API without the route changes nothing.

import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/services/ride_swap_api.dart';
import 'package:riden_driver_app/services/swap_offer_push.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/device_harness.dart';

String _in(Duration d) => DateTime.now().add(d).toUtc().toIso8601String();

Map<String, dynamic> _push({
  String? id = 'ride-3',
  String? expires,
  bool distance = true,
}) => {
  'type': 'swap_offer',
  'ride_id': ?id,
  'rider_first_name': 'Sam',
  'pickup_short': 'Waterfront Stn',
  'dropoff_short': 'Kitsilano Beach',
  'ride_type': 'Comfort',
  'expires_at': expires ?? _in(const Duration(seconds: 60)),
  if (distance) 'pickup_distance_m': '420',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  group('RideSwapApi.parseOffer', () {
    test('reads {"offer": {...}} with string fields', () {
      final o = RideSwapApi.parseOffer(
        jsonEncode({'offer': _push()..remove('type')}),
      )!;
      expect(o.rideId, 'ride-3');
      expect(o.riderFirstName, 'Sam');
      expect(o.pickupDistanceM, 420);
    });

    test('null offer, no offer key, junk: null', () {
      expect(RideSwapApi.parseOffer('{"offer": null}'), isNull);
      expect(RideSwapApi.parseOffer('{}'), isNull);
      expect(RideSwapApi.parseOffer('not json'), isNull);
      expect(RideSwapApi.parseOffer('{"offer": {"ride_id": ""}}'), isNull);
    });
  });

  group('push routing (seams)', () {
    late List<String> calls;
    late DateTime now;

    setUp(() {
      calls = [];
      now = DateTime(2026, 10, 22, 12);
      SwapOfferPush.clock = () => now;
      SwapOfferPush.show = (d) => calls.add('show:${d['ride_id']}');
      SwapOfferPush.check = () async => calls.add('check');
    });
    tearDown(() => SwapOfferPush.I.resetForTests());

    bool route(Map<String, dynamic> d, {bool cold = false, bool opened = false}) =>
        NotificationRouter.handle(
          RemoteMessage(data: d),
          coldStart: cold,
          opened: opened,
        );

    test('complete foreground push: shown from its own data, no fetch', () {
      expect(route(_push()), isTrue);
      expect(calls, ['show:ride-3']);
    });

    test('a tap on a complete push still shows it from the data', () {
      expect(route(_push(), opened: true), isTrue);
      expect(calls, ['show:ride-3']);
    });

    test('incomplete push (no ride id): fetch', () {
      expect(route(_push(id: null)), isTrue);
      expect(calls, ['check']);
    });

    test('push without expires_at: fetch', () {
      final d = _push()..['expires_at'] = '';
      expect(route(d), isTrue);
      expect(calls, ['check']);
    });

    test('cold start: fetch, not the (old) push data', () {
      expect(route(_push(), cold: true), isTrue);
      expect(calls, ['check']);
    });

    test('a show that fails (controller not up) falls back to a fetch', () {
      SwapOfferPush.show = (_) => throw StateError('no controller');
      expect(route(_push()), isTrue);
      expect(calls, ['check']);
    });

    test('a bell row opens by fetching', () {
      expect(NotificationRouter.openFromData(_push()), isTrue);
      expect(calls, ['check']);
    });

    test('resume within the window checks once; later resumes do not', () {
      route(_push());
      calls.clear();
      now = now.add(const Duration(seconds: 30));
      SwapOfferPush.I.didChangeAppLifecycleState(AppLifecycleState.resumed);
      SwapOfferPush.I.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(calls, ['check']);
    });

    test('resume long after the push, or without one: nothing', () {
      SwapOfferPush.I.didChangeAppLifecycleState(AppLifecycleState.resumed);
      route(_push());
      calls.clear();
      now = now.add(const Duration(minutes: 5));
      SwapOfferPush.I.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(calls, isEmpty);
    });

    test('pause is not a resume', () {
      route(_push());
      calls.clear();
      SwapOfferPush.I.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(calls, isEmpty);
    });

    test('the controller coming up after a recent push checks', () {
      route(_push(), cold: true);
      calls.clear();
      SwapOfferPush.I.onControllerReady();
      expect(calls, ['check']);
    });
  });

  group('through the real BookingController', () {
    late Wire wire;
    late Map<String, http.Response Function(http.Request)> routes;

    FutureOr<http.Response> respond(http.Request r) {
      final custom = routes['${r.method} ${r.url.path}'];
      if (custom != null) return custom(r);
      if (r.url.path.endsWith('/driver-rides/activities')) {
        return json({'items': <Object>[]});
      }
      if (r.url.path.endsWith('/driver-rides/available')) return json(<Object>[]);
      return json({'detail': 'Not Found'}, 404);
    }

    setUp(() {
      Rig().install();
      wire = Wire();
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
      SwapOfferPush.I.resetForTests();
      Get.delete<BookingController>(force: true);
      Get.delete<AuthController>(force: true);
      await ArsbTelemetryService.I.stop();
      uninstallArsbSeams();
    });

    Future<BookingController> boot() async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      final b = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      return b;
    }

    test('push -> swap offer on the controller, with distance', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        NotificationRouter.handle(RemoteMessage(data: _push()));
        expect(b.swapOffer.value!.rideId, 'ride-3');
        expect(b.swapOffer.value!.pickupDistanceM, 420);
        expect(wire.to('GET /driver-rides/swap-offer'), isEmpty);
      });
    });

    test('push for an offer that already ran out is ignored', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        NotificationRouter.handle(RemoteMessage(
          data: _push(expires: _in(const Duration(seconds: -5))),
        ));
        expect(b.swapOffer.value, isNull);
      });
    });

    test('the same ride pushed again does not reset the card', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        NotificationRouter.handle(RemoteMessage(data: _push()));
        final first = b.swapOffer.value;
        b.swapAccepting.value = true;
        NotificationRouter.handle(RemoteMessage(data: _push()));
        expect(identical(b.swapOffer.value, first), isTrue);
        expect(b.swapAccepting.value, isTrue);
      });
    });

    test('cold start reads GET /driver-rides/swap-offer', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['GET /driver-rides/swap-offer'] = (_) => json({
          'offer': _push()..remove('type'),
        });
        NotificationRouter.handle(RemoteMessage(data: _push()), coldStart: true);
        await pumpEventQueue(times: 20);
        expect(wire.to('GET /driver-rides/swap-offer'), hasLength(1));
        expect(b.swapOffer.value!.rideId, 'ride-3');
      });
    });

    test('{"offer": null} and a 404 change nothing', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['GET /driver-rides/swap-offer'] = (_) => json({'offer': null});
        await b.checkSwapOffer();
        expect(b.swapOffer.value, isNull);
        routes.remove('GET /driver-rides/swap-offer');
        await b.checkSwapOffer();
        expect(b.swapOffer.value, isNull);
      });
    });

    test('an expired offer from the server is ignored', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['GET /driver-rides/swap-offer'] = (_) => json({
          'offer': _push(expires: _in(const Duration(seconds: -5))),
        });
        await b.checkSwapOffer();
        expect(b.swapOffer.value, isNull);
      });
    });
  });
}
