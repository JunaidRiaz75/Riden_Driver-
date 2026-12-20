// Trip stops (DESIGN §4.2 / §4.3): stop progress over the id routes with the
// index fallback, Skip with a reason, 409 STOP_OUT_OF_ORDER; the route-change
// banner from the socket frame, the push and the poll, each change announced
// once; the offer card refreshing in place on `ride_offer_updated`.

import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/route_change_event.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/services/route_change_inbox.dart';
import 'package:riden_driver_app/services/stop_progress_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/device_harness.dart';

Map<String, dynamic> stop(
  String? id,
  String address, {
  String status = 'pending',
  double lat = 49.28,
}) => {
  'id': ?id,
  'lat': lat,
  'lng': -123.12,
  'address': address,
  'status': status,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Wire wire;

  /// The ride GET /driver-rides/ride-1/live answers with.
  late Map<String, dynamic> live;

  /// Per-path overrides: "METHOD /path" -> response.
  late Map<String, http.Response Function(http.Request)> routes;

  Map<String, dynamic> ride({
    List<Map<String, dynamic>>? stops,
    int routeChanges = 0,
    String status = 'started',
  }) => {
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
    'route_change_count': routeChanges,
    'destination_change_count': 0,
    'stops':
        stops ??
        [
          stop('s1', '5 First Ave, Vancouver'),
          stop('s2', '7 Second Ave, Vancouver'),
        ],
  };

  FutureOr<http.Response> respond(http.Request r) {
    final line = '${r.method} ${r.url.path}';
    final custom = routes[line];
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
    return json({'detail': 'Not Found'}, 404);
  }

  setUp(() {
    // Snackbars size themselves with ScreenUtil, which the app initialises
    // at start-up.
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
    Rig().install();
    wire = Wire();
    live = ride();
    routes = {};
    RouteChangeInbox.I.resetForTests();
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'refresh_token': 'refresh-1',
      'user_id': 'driver-1',
    });
    Get.reset();
  });

  tearDown(() async {
    if (Get.isRegistered<BookingController>()) {
      Get.find<BookingController>().dismissRouteBanner();
    }
    Get.delete<BookingController>(force: true);
    Get.delete<AuthController>(force: true);
    await ArsbTelemetryService.I.stop();
    uninstallArsbSeams();
    FCMService.tokenReader = null;
    FCMService.tokenDeleter = null;
    RouteChangeInbox.I.resetForTests();
  });

  Future<BookingController> bootOnRide() async {
    Get.put(AuthController());
    await Get.find<AuthController>().ready;
    final booking = Get.put(BookingController());
    await pumpEventQueue(times: 40);
    await booking.fetchActiveBooking();
    await pumpEventQueue(times: 20);
    expect(booking.currentBooking?.stringId, 'ride-1');
    return booking;
  }

  List<http.Request> posts(String suffix) => wire.requests
      .where((r) => r.method == 'POST' && r.url.path.endsWith(suffix))
      .toList();
  int liveReads() => wire.requests
      .where((r) => r.url.path.endsWith('/driver-rides/ride-1/live'))
      .length;

  group('stop progress', () {
    test('arrive uses the id route and puts the answer on screen', () async {
      await withServer(wire, respond, () async {
        final b = await bootOnRide();
        routes['POST /driver-rides/ride-1/stops/by-id/s1/arrive'] = (_) => json(
          ride(
            stops: [
              stop('s1', '5 First Ave', status: 'arrived'),
              stop('s2', '7 Second Ave'),
            ],
          ),
        );
        expect(await b.arriveAtStop('ride-1', 0), isTrue);
        expect(posts('/stops/by-id/s1/arrive'), hasLength(1));
        expect(posts('/stops/0/arrive'), isEmpty);
        expect(b.currentBooking!.stops.first.isCurrent, isTrue);
      });
    });

    test('a 404/405 on the id route falls back to the index route', () async {
      for (final status in [404, 405]) {
        wire = Wire();
        await withServer(wire, respond, () async {
          final b = await bootOnRide();
          routes['POST /driver-rides/ride-1/stops/by-id/s2/depart'] = (_) =>
              json({'detail': 'Not Found'}, status);
          routes['POST /driver-rides/ride-1/stops/1/depart'] = (_) => json(
            ride(
              stops: [
                stop('s1', 'a', status: 'departed'),
                stop('s2', 'b', status: 'completed'),
              ],
            ),
          );
          expect(await b.departStop('ride-1', 1), isTrue, reason: '$status');
          expect(posts('/stops/1/depart'), hasLength(1));
          expect(
            b.currentBooking!.nextStopIndex,
            -1,
            reason: 'departed and the older "completed" are both done',
          );
        });
        Get.delete<BookingController>(force: true);
        Get.delete<AuthController>(force: true);
      }
    });

    test(
      'a stop without an id (older server) goes straight to the index route',
      () async {
        live = ride(stops: [stop(null, 'a'), stop(null, 'b')]);
        await withServer(wire, respond, () async {
          final b = await bootOnRide();
          routes['POST /driver-rides/ride-1/stops/0/arrive'] = (_) => json(
            ride(
              stops: [
                stop(null, 'a', status: 'arrived'),
                stop(null, 'b'),
              ],
            ),
          );
          expect(await b.arriveAtStop('ride-1', 0), isTrue);
          expect(
            wire.requests.where((r) => r.url.path.contains('by-id')),
            isEmpty,
          );
        });
      },
    );

    test(
      'skip sends the reason; the stop is then done for navigation',
      () async {
        await withServer(wire, respond, () async {
          final b = await bootOnRide();
          routes['POST /driver-rides/ride-1/stops/by-id/s1/skip'] = (_) => json(
            ride(
              stops: [
                stop('s1', 'a', status: 'skipped'),
                stop('s2', 'b'),
              ],
            ),
          );
          expect(
            await b.skipStop('ride-1', 0, 'Rider asked to skip it'),
            isTrue,
          );
          final sent = posts('/stops/by-id/s1/skip').single;
          expect(jsonDecode(sent.body), {'reason': 'Rider asked to skip it'});
          expect(b.currentBooking!.stops.first.isSkipped, isTrue);
          expect(b.currentBooking!.nextStopIndex, 1);
        });
      },
    );

    test(
      'a server with no skip route at all hides Skip for the session',
      () async {
        await withServer(wire, respond, () async {
          final b = await bootOnRide();
          expect(b.stopSkipSupported, isTrue);
          expect(await b.skipStop('ride-1', 0, 'Other'), isFalse);
          expect(posts('/stops/by-id/s1/skip'), hasLength(1));
          expect(posts('/stops/0/skip'), hasLength(1));
          expect(b.stopSkipSupported, isFalse);
        });
      },
    );

    test(
      '409 STOP_OUT_OF_ORDER re-reads the ride and names the next stop',
      () async {
        await withServer(wire, respond, () async {
          final b = await bootOnRide();
          routes['POST /driver-rides/ride-1/stops/by-id/s2/arrive'] = (_) =>
              json({
                'detail': {
                  'code': 'STOP_OUT_OF_ORDER',
                  'message': 'Finish stop 1 first',
                  'next_stop_id': 's1',
                },
              }, 409);
          final before = liveReads();
          expect(await b.arriveAtStop('ride-1', 1), isFalse);
          expect(liveReads(), before + 1, reason: 'the stop list is refreshed');
          expect(b.currentBooking!.stops[1].isPending, isTrue);
          expect(
            posts('/stops/1/arrive'),
            isEmpty,
            reason: 'a 409 is an answer, not a missing route',
          );
        });
      },
    );
  });

  group('StopProgressApi', () {
    test('reads the next stop from a 409 and describes it', () async {
      final api = StopProgressApi(
        post: (url, {body}) async => http.Response(
          jsonEncode({
            'detail': {'code': 'STOP_OUT_OF_ORDER', 'next_stop_id': 's1'},
          }),
          409,
        ),
      );
      final stops = [
        RideStopModel.fromJson(stop('s1', '5 First Ave, Vancouver')),
        RideStopModel.fromJson(stop('s2', '7 Second Ave')),
      ];
      final r = await api.send('ride-1', stops, 1, StopAction.arrive);
      expect(r.status, StopProgressStatus.outOfOrder);
      expect(r.nextStopId, 's1');
      expect(
        StopProgressApi.describeStop(stops, r.nextStopId),
        'Stop 1 · 5 First Ave',
      );
    });

    test(
      'network errors and out-of-range indexes fail without throwing',
      () async {
        final api = StopProgressApi(
          post: (url, {body}) async => throw Exception('x'),
        );
        final stops = [RideStopModel.fromJson(stop('s1', 'a'))];
        expect(
          (await api.send('r', stops, 0, StopAction.depart)).status,
          StopProgressStatus.failed,
        );
        expect(
          (await api.send('r', stops, 3, StopAction.depart)).status,
          StopProgressStatus.failed,
        );
      },
    );
  });

  group('route change banner', () {
    Map<String, dynamic> frame(String type, {Map<String, dynamic>? extra}) => {
      'event': 'ride_route_updated',
      'ride_id': 'ride-1',
      'change_type': type,
      'by_role': 'passenger',
      'dropoff_address': '9 Drop St, Vancouver',
      'dropoff_lat': 49.30,
      'dropoff_lng': -123.14,
      'stops': live['stops'],
      'estimated_fare': 27.0,
      ...?extra,
    };

    test('"Rider added a stop": banner, re-read, new stop list', () async {
      await withServer(wire, respond, () async {
        final b = await bootOnRide();
        live = ride(
          routeChanges: 1,
          stops: [
            stop('s1', 'a'),
            stop('s2', 'b'),
            stop('s3', '11 Third Ave, Vancouver'),
          ],
        );
        final before = liveReads();
        DriverSocketService.I.handleFrameForTest(frame('stop_added'));
        await pumpEventQueue(times: 40);
        expect(b.routeBanner.value?.headline, 'Rider added a stop');
        expect(liveReads(), before + 1);
        expect(b.currentBooking!.stops, hasLength(3));
        expect(b.currentBooking!.routeChangeCount, 1);
      });
    });

    test(
      'the double frame and the destination_changed alias: one banner, one re-read',
      () async {
        await withServer(wire, respond, () async {
          final b = await bootOnRide();
          live = ride(routeChanges: 1);
          final before = liveReads();
          final f = frame(
            'destination_changed',
            extra: {
              'new_destination': {'address': '42 New Pl, Vancouver'},
            },
          );
          DriverSocketService.I.handleFrameForTest(f);
          DriverSocketService.I.handleFrameForTest(Map.of(f));
          DriverSocketService.I.handleFrameForTest(
            {...f, 'event': 'destination_changed'}..remove('change_type'),
          );
          await pumpEventQueue(times: 40);
          expect(b.routeBanner.value?.headline, 'New destination');
          expect(b.routeBanner.value?.detail, 'Now going to 42 New Pl');
          expect(liveReads(), before + 1);
        });
      },
    );

    test(
      'the push after the frame for the same change refreshes but does not re-announce',
      () async {
        await withServer(wire, respond, () async {
          final b = await bootOnRide();
          DriverSocketService.I.handleFrameForTest(frame('stop_removed'));
          await pumpEventQueue(times: 40);
          final first = b.routeBanner.value;
          expect(first?.headline, 'Rider removed a stop');
          b.dismissRouteBanner();
          final handled = NotificationRouter.handle(
            RemoteMessage(
              data: const {
                'type': 'ride_route_updated',
                'ride_id': 'ride-1',
                'kind': 'stop_removed',
              },
            ),
          );
          await pumpEventQueue(times: 40);
          expect(handled, isTrue);
          expect(b.routeBanner.value, isNull, reason: 'already told');
        });
      },
    );

    test('a push on its own (the socket was down) announces it', () async {
      await withServer(wire, respond, () async {
        final b = await bootOnRide();
        final before = liveReads();
        NotificationRouter.handle(
          RemoteMessage(
            data: const {
              'type': 'ride_route_updated',
              'ride_id': 'ride-1',
              'kind': 'destination_changed',
            },
          ),
          opened: true,
        );
        await pumpEventQueue(times: 40);
        expect(b.routeBanner.value?.kind, RouteChangeKind.destinationChanged);
        expect(liveReads(), before + 1);
      });
    });

    test('the poll catches a change the frame and push missed', () async {
      await withServer(wire, respond, () async {
        final b = await bootOnRide();
        b.startCancellationWatcher('ride-1');
        live = ride(
          routeChanges: 1,
          stops: [stop('s1', 'a'), stop('s2', 'b'), stop('s3', 'c')],
        );
        b.pokeCancellationWatcher();
        await pumpEventQueue(times: 60);
        expect(b.routeBanner.value?.headline, 'Rider added a stop');
        expect(b.currentBooking!.stops, hasLength(3));
        // The next poll sees nothing new.
        b.dismissRouteBanner();
        b.pokeCancellationWatcher();
        await pumpEventQueue(times: 60);
        expect(b.routeBanner.value, isNull);
        b.stopCancellationWatcher();
      });
    });

    test('a frame for another ride is ignored', () async {
      await withServer(wire, respond, () async {
        final b = await bootOnRide();
        final before = liveReads();
        DriverSocketService.I.handleFrameForTest(
          frame('stop_added')..['ride_id'] = 'ride-9',
        );
        await pumpEventQueue(times: 40);
        expect(b.routeBanner.value, isNull);
        expect(liveReads(), before);
      });
    });
  });

  group('offer card', () {
    Map<String, dynamic> offer({List<Map<String, dynamic>>? stops}) => {
      'id': 'offer-1',
      'status': 'requested',
      'pickup_lat': 49.27,
      'pickup_lng': -123.10,
      'dropoff_lat': 49.30,
      'dropoff_lng': -123.14,
      'pickup_address': '1 Pickup Rd',
      'dropoff_address': '9 Drop St',
      'estimated_fare': 20.0,
      'driver_earning_estimate': 15.0,
      'currency': 'CAD',
      'stops': ?stops,
    };

    test(
      'ride_offer stops show before /available carries them; ride_offer_updated refreshes in place',
      () async {
        var available = offer();
        routes['GET /driver-rides/available'] = (_) => json([available]);
        await withServer(wire, respond, () async {
          Get.put(AuthController());
          await Get.find<AuthController>().ready;
          final b = Get.put(BookingController());
          await pumpEventQueue(times: 40);
          DriverSocketService.I.handleFrameForTest({
            'event': 'ride_offer',
            'ride_id': 'offer-1',
            'stop_count': 1,
            'stops': [
              {
                'id': 's1',
                'address': '5 First Ave',
                'latitude': 49.28,
                'longitude': -123.11,
              },
            ],
          });
          await pumpEventQueue(times: 40);
          expect(b.currentBooking?.stringId, 'offer-1');
          expect(b.currentBooking!.stops.single.address, '5 First Ave');
          expect(b.currentBooking!.stops.single.lat, 49.28);

          available = offer(
            stops: [stop('s1', '5 First Ave'), stop('s2', '7 Second Ave')],
          )..['driver_earning_estimate'] = 20.0;
          final reads = wire.to('GET /driver-rides/available').length;
          DriverSocketService.I.handleFrameForTest({
            'event': 'ride_offer_updated',
            'ride_id': 'offer-1',
            'stops': [
              {
                'id': 's1',
                'address': '5 First Ave',
                'latitude': 49.28,
                'longitude': -123.11,
              },
              {
                'id': 's2',
                'address': '7 Second Ave',
                'latitude': 49.29,
                'longitude': -123.12,
              },
            ],
            // The driver copy re-quotes the net estimate; an older
            // server's rider fare is never shown.
            'estimated_fare': 26.0,
            'driver_earning_estimate': 20.0,
            // The API's spelling on this frame (not new_destination).
            'dropoff': {
              'latitude': 49.30,
              'longitude': -123.13,
              'address': '9 Third Ave',
            },
          });
          // In place, before the re-read lands.
          expect(b.currentBooking!.destinationAddress, '9 Third Ave');
          expect(b.currentBooking!.stops, hasLength(2));
          expect(b.currentBooking!.offerAmountLabel, r'C$20.00');
          expect(b.currentBooking!.offerAmountLabel, isNot(contains('26')));
          expect(b.currentBooking!.estimateDeltaLabel, r'+C$5.00');
          expect(b.offerRouteUpdated.value, 'offer-1');
          await pumpEventQueue(times: 40);
          expect(wire.to('GET /driver-rides/available').length, reads + 1);
          expect(b.currentBooking!.stops, hasLength(2));
        });
      },
    );

    test('ride_offer_updated for another offer changes nothing', () async {
      routes['GET /driver-rides/available'] = (_) => json([offer()]);
      await withServer(wire, respond, () async {
        Get.put(AuthController());
        await Get.find<AuthController>().ready;
        final b = Get.put(BookingController());
        await pumpEventQueue(times: 40);
        await b.fetchAvailableRides();
        DriverSocketService.I.handleFrameForTest({
          'event': 'ride_offer_updated',
          'ride_id': 'offer-2',
          'stops': [stop('s1', 'x')],
        });
        expect(b.currentBooking!.stops, isEmpty);
        expect(b.offerRouteUpdated.value, isNull);
      });
    });
  });
}
