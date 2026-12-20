// Wrong-car swap, driver side, through the real BookingController and a
// scripted server:
// - Start with another rider's PIN: 409 SWAP_AVAILABLE -> dialog -> confirm
//   makes the other ride the started active ride; Back asks for the PIN
//   again; confirm refusals refetch; PIN_ATTEMPTS closes the dialog;
// - swap_offer: accept / decline / timeout / expired;
// - ride_swapped_away clears the active ride with a banner and no cancel UI;
// - frames for unrelated rides are ignored; offline never sends.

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
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/ride_swap.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/offline_layer.dart';
import 'package:riden_driver_app/services/ride_swap_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/arsb_fakes.dart';
import '../support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Wire wire;
  late Map<String, dynamic> live;
  late Map<String, http.Response Function(http.Request)> routes;
  late int prompts;
  late List<String> typed;
  late List<(SwapCandidate, String)> asked;
  late bool take;

  Map<String, dynamic> ride(String id, String status, {String rider = 'Sam Lee'}) => {
    'id': id,
    'status': status,
    'pickup_lat': 49.27,
    'pickup_lng': -123.10,
    'dropoff_lat': 49.30,
    'dropoff_lng': -123.14,
    'pickup_address': '1 Pickup Rd, Vancouver',
    'dropoff_address': '9 Drop St, Vancouver',
    'currency': 'CAD',
    'pickup_pin_required': true,
    'passenger': {'name': rider},
  };

  FutureOr<http.Response> respond(http.Request r) {
    final custom = routes['${r.method} ${r.url.path}'];
    if (custom != null) return custom(r);
    if (r.url.path.endsWith('/driver-rides/ride-1/live')) {
      return json({'ride': live});
    }
    if (r.url.path.endsWith('/driver-rides/activities')) {
      return json({'items': [live]});
    }
    if (r.url.path.endsWith('/driver-rides/available')) return json(<Object>[]);
    return json({'detail': 'Not Found'}, 404);
  }

  const swapBody = {
    'detail': {
      'code': 'SWAP_AVAILABLE',
      'message': 'This PIN belongs to another rider\'s trip nearby.',
      'swap': {
        'ride_id': 'ride-2',
        'rider_first_name': 'Priya',
        'dropoff_short': 'Granville St & W 4th Ave',
        'ride_type': 'Standard',
        'expires_at': '2099-01-01T00:00:00Z',
      },
    },
  };

  List<http.Request> starts() => wire.to('POST /driver-rides/ride-1/start');
  List<http.Request> confirms() => wire.to('POST /driver-rides/ride-1/swap/confirm');

  /// The start route answers SWAP_AVAILABLE until the swap is taken.
  void swapAvailable() {
    routes['POST /driver-rides/ride-1/start'] = (_) => json(swapBody, 409);
    routes['POST /driver-rides/ride-1/swap/confirm'] = (_) =>
        json(ride('ride-2', 'started', rider: 'Priya Rao'));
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
    live = ride('ride-1', 'driver_arrived');
    routes = {};
    prompts = 0;
    typed = ['4821'];
    asked = [];
    take = true;
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'refresh_token': 'refresh-1',
      'user_id': 'driver-1',
    });
    Get.reset();
    OfflineLayer.resetForTests();
    OfflineActionQueue.I.clear();
    BookingController.pickupPinSeen = false;
    FeatureFlags.offlineActionQueue = true;
  });

  tearDown(() async {
    FeatureFlags.resetForTests();
    BookingController.pickupPinSeen = false;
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
    booking.pickupPinPrompt = ({String? notice}) async {
      prompts++;
      return typed.isEmpty ? null : typed.removeAt(0);
    };
    booking.swapPrompt = (swap, rider) async {
      asked.add((swap, rider));
      return take;
    };
    return booking;
  }

  Future<void> offline() =>
      ConnectionMonitor.I.onTransport([ConnectivityResult.none]);

  group('parsing', () {
    test('SWAP_AVAILABLE body', () {
      final s = SwapCandidate.fromBody(jsonEncode(swapBody))!;
      expect(s.rideId, 'ride-2');
      expect(s.riderFirstName, 'Priya');
      expect(s.dropoffShort, 'Granville St & W 4th Ave');
      expect(s.rideType, 'Standard');
      expect(s.expiresAt, isNotNull);
    });

    test('unreadable bodies give no candidate', () {
      expect(SwapCandidate.fromBody('nope'), isNull);
      expect(SwapCandidate.fromBody('{"detail":"x"}'), isNull);
      expect(SwapCandidate.fromBody('{"detail":{"swap":{}}}'), isNull);
    });

    test('swap_offer frame; a far-off expires_at is capped', () {
      final now = DateTime(2026, 10, 20, 9);
      final o = SwapOffer.tryParse({
        'ride_id': 'r',
        'rider_first_name': 'Sam',
        'expires_at': '2099-01-01T00:00:00Z',
      }, now: now)!;
      expect(o.remainingAt(now), swapOfferMaxWindow);
      expect(SwapOffer.tryParse({'rider_first_name': 'Sam'}), isNull);
      expect(
        SwapOffer.tryParse({'ride_id': 'r'}, now: now)!.remainingAt(now),
        swapOfferDefaultWindow,
      );
    });

    test('pickup_distance_m: whole metres, null when absent or bad', () {
      SwapOffer? o(Object? v) =>
          SwapOffer.tryParse({'ride_id': 'r', 'pickup_distance_m': v});
      expect(o(40)!.pickupDistanceM, 40);
      expect(o(40.6)!.pickupDistanceM, 41);
      expect(o('25')!.pickupDistanceM, 25);
      expect(o(null)!.pickupDistanceM, isNull);
      expect(o(-3)!.pickupDistanceM, isNull);
      expect(SwapOffer.tryParse({'ride_id': 'r'})!.pickupDistanceM, isNull);
    });

    test('confirm refusals keep the server message; only the code decides',
        () {
      SwapCallResult r(int status, String code, [String msg = 'server says']) =>
          SwapCallResult.fromResponse(
            status,
            jsonEncode({'detail': {'code': code, 'message': msg}}),
          );
      for (final (status, code) in [
        (403, 'SWAP_PIN_INVALID'),
        (409, 'SWAP_ALREADY_USED'),
        (409, 'SWAP_TOO_FAR'),
        (409, 'SWAP_LOCATION_STALE'),
        (409, 'SWAP_CAR_MISMATCH'),
      ]) {
        final res = r(status, code);
        expect(res.kind, SwapCallKind.refused, reason: code);
        expect(res.message, 'server says', reason: code);
      }
      expect(r(429, 'PIN_ATTEMPTS').kind, SwapCallKind.attempts);
      // A 429 is not PIN_ATTEMPTS unless the code says so.
      expect(r(429, 'SOMETHING_ELSE').kind, SwapCallKind.refused);
      final limit = r(429, 'SWAP_LIMIT');
      expect(limit.kind, SwapCallKind.limit);
      expect(limit.message, 'Swaps are paused on this account — contact support');
      expect(r(409, 'RIDE_STATE_CHANGED').kind, SwapCallKind.stateChanged);
      expect(r(409, 'SWAP_OFFER_EXPIRED').kind, SwapCallKind.expired);
    });

    test('the driver-facing strings', () {
      expect(
        pinAttemptsMessage,
        'Too many PIN tries. Ask the rider to check their code.',
      );
      expect(
        const SwapAwayNotice(rideId: 'r', riderFirstName: 'Priya').body,
        'Priya\'s trip moved to another driver. No effect on your rating.',
      );
    });

    test('swapped on a ride payload is read, absent is false', () {
      expect(BookingModel.fromJson(ride('a', 'started')).swapped, isFalse);
      expect(
        BookingModel.fromJson({...ride('a', 'started'), 'swapped': true}).swapped,
        isTrue,
      );
    });
  });

  group('Start with another rider\'s PIN', () {
    test('Take: confirm is sent and the other ride becomes the started ride',
        () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        swapAvailable();
        expect(await b.startRide('ride-1'), isTrue);
        // The dialog got the swap and the CURRENT rider's first name.
        expect(asked.single.$1.rideId, 'ride-2');
        expect(asked.single.$2, 'Sam');
        expect(starts(), hasLength(1));
        expect(wire.bodyOf(confirms().single), {
          'ride_id': 'ride-2',
          'pin': '4821',
        });
        final cur = b.currentBooking!;
        expect(cur.stringId, 'ride-2');
        expect(cur.status, 'started');
        expect(b.consumeSwapStart(), isTrue);
        expect(b.consumeSwapStart(), isFalse);
        expect(prompts, 1);
      });
    });

    test('Back: the PIN dialog opens again and a right PIN then starts',
        () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        swapAvailable();
        typed = ['4821', '1357'];
        var n = 0;
        b.swapPrompt = (swap, rider) async {
          asked.add((swap, rider));
          return n++ > 0; // Back the first time
        };
        routes['POST /driver-rides/ride-1/start'] = (r) =>
            (jsonDecode(r.body) as Map)['pin'] == '1357'
            ? json({'ok': 1})
            : json(swapBody, 409);
        expect(await b.startRide('ride-1'), isTrue);
        expect(prompts, 2);
        expect(confirms(), isEmpty);
        expect(b.currentBooking!.stringId, 'ride-1');
        expect(b.consumeSwapStart(), isFalse);
      });
    });

    test('Back then Cancel ends the Start with nothing taken', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        swapAvailable();
        take = false;
        typed = ['4821']; // second prompt: cancelled
        expect(await b.startRide('ride-1'), isFalse);
        expect(prompts, 2);
        expect(confirms(), isEmpty);
      });
    });

    test('confirm 409 RIDE_STATE_CHANGED: not started, the ride is re-read',
        () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        swapAvailable();
        routes['POST /driver-rides/ride-1/swap/confirm'] = (_) => json({
          'detail': {'code': 'RIDE_STATE_CHANGED', 'message': 'refresh'},
        }, 409);
        final before = wire.to('GET /driver-rides/ride-1/live').length;
        expect(await b.startRide('ride-1'), isFalse);
        expect(b.currentBooking!.stringId, 'ride-1');
        expect(wire.to('GET /driver-rides/ride-1/live').length, greaterThan(before));
        expect(b.consumeSwapStart(), isFalse);
      });
    });

    test('confirm refused for another reason: refetch too', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        swapAvailable();
        routes['POST /driver-rides/ride-1/swap/confirm'] = (_) =>
            json({'detail': {'code': 'SWAP_LIMIT', 'message': 'Too many swaps'}}, 409);
        final before = wire.to('GET /driver-rides/ride-1/live').length;
        expect(await b.startRide('ride-1'), isFalse);
        expect(wire.to('GET /driver-rides/ride-1/live').length, greaterThan(before));
      });
    });

    test('PIN_ATTEMPTS on Start closes the dialog for good', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/start'] = (_) => json({
          'detail': {'code': 'PIN_ATTEMPTS', 'message': 'locked'},
        }, 429);
        expect(await b.startRide('ride-1'), isFalse);
        expect(prompts, 1); // never reopened
        expect(asked, isEmpty);
        expect(starts(), hasLength(1));
      });
    });

    test('confirm 403 SWAP_PIN_INVALID: not started, the ride is re-read',
        () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        swapAvailable();
        routes['POST /driver-rides/ride-1/swap/confirm'] = (_) => json({
          'detail': {'code': 'SWAP_PIN_INVALID', 'message': 'That PIN is not valid'},
        }, 403);
        final before = wire.to('GET /driver-rides/ride-1/live').length;
        expect(await b.startRide('ride-1'), isFalse);
        expect(b.currentBooking!.stringId, 'ride-1');
        expect(wire.to('GET /driver-rides/ride-1/live').length, greaterThan(before));
      });
    });

    test('SWAP_LIMIT on Start (429) ends the Start without a new dialog',
        () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/start'] = (_) => json({
          'detail': {'code': 'SWAP_LIMIT', 'message': 'limit'},
        }, 429);
        expect(await b.startRide('ride-1'), isFalse);
        expect(prompts, 1);
        expect(asked, isEmpty);
      });
    });

    test('PIN_ATTEMPTS on confirm also ends the Start', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        swapAvailable();
        routes['POST /driver-rides/ride-1/swap/confirm'] = (_) => json({
          'detail': {'code': 'PIN_ATTEMPTS', 'message': 'locked'},
        }, 429);
        expect(await b.startRide('ride-1'), isFalse);
        expect(prompts, 1);
        expect(b.currentBooking!.stringId, 'ride-1');
      });
    });

    test('offline at confirm: nothing is sent, nothing is queued', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        swapAvailable();
        b.swapPrompt = (swap, rider) async {
          await offline();
          return true;
        };
        expect(await b.startRide('ride-1'), isFalse);
        expect(confirms(), isEmpty);
        expect(OfflineActionQueue.I.isEmpty, isTrue);
        expect(b.currentBooking!.stringId, 'ride-1');
      });
    });

    test('an unreadable SWAP_AVAILABLE body is a plain failure', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/start'] = (_) => json({
          'detail': {'code': 'SWAP_AVAILABLE', 'message': 'x'},
        }, 409);
        expect(await b.startRide('ride-1'), isFalse);
        expect(asked, isEmpty);
        expect(prompts, 1);
      });
    });
  });

  group('swap_offer', () {
    Map<String, dynamic> frame({
      String id = 'ride-3',
      DateTime? expires,
    }) => {
      'event': 'swap_offer',
      'ride_id': id,
      'rider_first_name': 'Sam',
      'pickup_short': 'Waterfront Stn',
      'dropoff_short': 'Kitsilano Beach',
      'ride_type': 'Comfort',
      'expires_at': (expires ?? DateTime.now().add(const Duration(seconds: 60)))
          .toUtc()
          .toIso8601String(),
    };

    test('Accept: POST accept, the offered ride becomes the active ride',
        () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-3/swap/accept'] = (_) =>
            json(ride('ride-3', 'driver_assigned'));
        DriverSocketService.I.handleFrameForTest(frame());
        expect(b.swapOffer.value!.rideId, 'ride-3');
        expect(b.swapOffer.value!.riderFirstName, 'Sam');
        expect(await b.acceptSwapOffer('ride-3'), isTrue);
        expect(wire.to('POST /driver-rides/ride-3/swap/accept'), hasLength(1));
        expect(b.swapOffer.value, isNull);
        expect(b.currentBooking!.stringId, 'ride-3');
        expect(b.currentBooking!.status, 'driver_assigned');
      });
    });

    test('Decline: POST decline, the card is gone', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-3/swap/decline'] = (_) => json({'ok': 1});
        b.onSwapOfferFrame(frame());
        await b.declineSwapOffer('ride-3');
        expect(wire.to('POST /driver-rides/ride-3/swap/decline'), hasLength(1));
        expect(b.swapOffer.value, isNull);
        expect(b.currentBooking!.stringId, 'ride-1');
      });
    });

    test('timeout: the card goes by itself, nothing is sent', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        b.onSwapOfferFrame(
          frame(expires: DateTime.now().add(const Duration(milliseconds: 600))),
        );
        expect(b.swapOffer.value, isNotNull);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        expect(b.swapOffer.value, isNull);
        expect(wire.to('POST /driver-rides/ride-3/swap/decline'), isEmpty);
        expect(wire.to('POST /driver-rides/ride-3/swap/accept'), isEmpty);
      });
    });

    test('409 SWAP_OFFER_EXPIRED dismisses the card', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-3/swap/accept'] = (_) => json({
          'detail': {'code': 'SWAP_OFFER_EXPIRED', 'message': 'late'},
        }, 409);
        b.onSwapOfferFrame(frame());
        expect(await b.acceptSwapOffer('ride-3'), isFalse);
        expect(b.swapOffer.value, isNull);
        expect(b.currentBooking!.stringId, 'ride-1');
      });
    });

    test('a connection error keeps the card for another try', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-3/swap/accept'] = (_) =>
            throw http.ClientException('no route');
        b.onSwapOfferFrame(frame());
        expect(await b.acceptSwapOffer('ride-3'), isFalse);
        expect(b.swapOffer.value, isNotNull);
        expect(b.swapAccepting.value, isFalse);
      });
    });

    test('offline: Accept sends nothing and queues nothing', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        b.onSwapOfferFrame(frame());
        await offline();
        expect(await b.acceptSwapOffer('ride-3'), isFalse);
        expect(wire.to('POST /driver-rides/ride-3/swap/accept'), isEmpty);
        expect(OfflineActionQueue.I.isEmpty, isTrue);
        expect(b.swapOffer.value, isNotNull);
      });
    });

    test('frames with no ride or no time left are ignored', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        DriverSocketService.I.handleFrameForTest({'event': 'swap_offer'});
        expect(b.swapOffer.value, isNull);
        b.onSwapOfferFrame(
          frame(expires: DateTime.now().subtract(const Duration(seconds: 5))),
        );
        expect(b.swapOffer.value, isNull);
        // Accept for a ride that is not on offer does nothing.
        expect(await b.acceptSwapOffer('ride-9'), isFalse);
        expect(wire.requests.where((r) => r.url.path.contains('/swap/')), isEmpty);
      });
    });
  });

  group('ride_swapped_away', () {
    test('clears the active ride: banner, no cancel UI, no earnings', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        expect(b.currentBooking!.stringId, 'ride-1');
        DriverSocketService.I.handleFrameForTest({
          'event': 'ride_swapped_away',
          'ride_id': 'ride-1',
          'message': 'Your rider got into another Riden car.',
        });
        expect(b.currentBooking, isNull);
        expect(b.swappedAwayAlert.value, 'ride-1');
        expect(b.swapAwayNotice.value!.body,
            'Sam\'s trip moved to another driver. No effect on your rating.');
        // None of the rider-cancel / completion state is touched.
        expect(b.cancelledRideAlert.value, isNull);
        expect(b.cancelledRideMessage, isNull);
        expect(b.cancelledRideTitle, isNull);
        expect(b.lastCompletion.value, isNull);
        expect(wire.requests.where((r) => r.url.path.endsWith('/cancel')), isEmpty);
        b.endSession();
      });
    });

    test('a frame for another ride is ignored', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        DriverSocketService.I.handleFrameForTest({
          'event': 'ride_swapped_away',
          'ride_id': 'ride-77',
        });
        expect(b.currentBooking!.stringId, 'ride-1');
        expect(b.swappedAwayAlert.value, isNull);
        expect(b.swapAwayNotice.value, isNull);
      });
    });

    test('after accepting the offered ride, the old ride\'s frame is ignored',
        () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-3/swap/accept'] = (_) =>
            json(ride('ride-3', 'driver_assigned'));
        b.onSwapOfferFrame({
          'ride_id': 'ride-3',
          'expires_at': DateTime.now()
              .add(const Duration(seconds: 60))
              .toUtc()
              .toIso8601String(),
        });
        expect(await b.acceptSwapOffer('ride-3'), isTrue);
        b.onRideSwappedAwayFrame({'ride_id': 'ride-1'});
        expect(b.currentBooking!.stringId, 'ride-3');
        expect(b.swapAwayNotice.value, isNull);
      });
    });
  });
}
