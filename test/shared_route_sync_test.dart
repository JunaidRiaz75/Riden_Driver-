// Part 3 A — one shared route: the driver app posts the line it draws for a
// live leg (POST /driver-rides/{ride_id}/route), behind the client flag
// `shared_route_enabled`, at most once per 10 s per leg, fire-and-forget.
// Also: the live line takes Mapbox's own congestion, and Google's route
// traffic only when the route came from OSRM (or Mapbox sent none).

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/route_congestion.dart';
import 'package:riden_driver_app/services/shared_route_sync.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/utils/polyline_codec.dart';
import 'package:riden_driver_app/utils/route_gradient.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';
import 'support/fake_timers.dart';

const _origin = LatLng(49.28, -123.12);
const _pickup = LatLng(49.2821, -123.1181);
const _line = [
  LatLng(49.2800, -123.1200),
  LatLng(49.2810, -123.1190),
  LatLng(49.2820, -123.1180),
];

Map<String, Object> _answer({List<String>? congestion}) => {
  'code': 'Ok',
  'routes': [
    {
      'duration': 300,
      'distance': 2700,
      'geometry': {
        'coordinates': [
          for (final p in _line) [p.longitude, p.latitude],
        ],
      },
      'legs': [
        {
          'steps': const [],
          if (congestion != null) 'annotation': {'congestion': congestion},
        },
      ],
    },
  ],
  'waypoints': [
    {
      'location': [-123.1200, 49.2800],
    },
    {
      'location': [-123.1181, 49.2821],
    },
  ],
};

void main() {
  group('SharedRouteSync', () {
    late FakeClock clock;
    late FakeTimers timers;
    late List<(Uri, Map<String, dynamic>)> posted;
    late bool on;
    late int status;
    late SharedRouteSync sync;

    setUp(() {
      clock = FakeClock();
      timers = FakeTimers(clock: clock);
      posted = [];
      on = true;
      status = 204;
      sync = SharedRouteSync(
        clock: clock.call,
        timer: timers.create,
        enabled: () => on,
        poster: (Uri u, {Object? body}) async {
          posted.add((u, jsonDecode(body as String) as Map<String, dynamic>));
          return http.Response('', status);
        },
      );
    });

    SharedRoutePostResult draw({
      String ride = 'ride-1',
      SharedRouteLeg leg = SharedRouteLeg.toPickup,
      String key = 'k1',
      double duration = 300,
      List<String>? congestion = const ['low', 'heavy'],
    }) => sync.routeDrawn(
      rideId: ride,
      leg: leg,
      routeKey: key,
      points: _line,
      distanceM: 2700,
      durationS: duration,
      congestion: congestion,
      source: RouteSource.mapbox,
    );

    test('posts the contract body', () async {
      expect(draw(), SharedRoutePostResult.sent);
      await pumpEventQueue();
      final (url, body) = posted.single;
      expect(url.path, endsWith('/driver-rides/ride-1/route'));
      expect(body.keys.toSet(), {
        'leg',
        'polyline6',
        'distance_m',
        'duration_s',
        'congestion',
        'source',
      });
      expect(body['leg'], 'to_pickup');
      expect(body['distance_m'], 2700);
      expect(body['duration_s'], 300);
      expect(body['congestion'], ['low', 'heavy']);
      expect(body['source'], 'mapbox');
      final back = PolylineCodec.decode(body['polyline6'] as String);
      expect(back, hasLength(3));
      expect(back.last.latitude, closeTo(49.282, 1e-6));
      expect(back.last.longitude, closeTo(-123.118, 1e-6));
    });

    test('congestion that does not fit the line goes as null', () async {
      draw(congestion: const ['low']);
      await pumpEventQueue();
      expect(posted.single.$2['congestion'], isNull);
      expect(posted.single.$2.containsKey('congestion'), isTrue);
    });

    test('flag off: nothing is posted', () async {
      on = false;
      expect(draw(), SharedRoutePostResult.skipped);
      await pumpEventQueue();
      expect(posted, isEmpty);
      expect(timers.all, isEmpty);
    });

    test('flag parsed only from JSON true', () {
      expect(
        ClientConfig.parse({'shared_route_enabled': true}).sharedRoute,
        isTrue,
      );
      for (final v in [false, 'true', 1, null]) {
        expect(
          ClientConfig.parse({'shared_route_enabled': v}).sharedRoute,
          isFalse,
        );
      }
      expect(ClientConfig.parse({}).sharedRoute, isFalse);
    });

    test('at most once per 10 s per leg: the latest route goes when the '
        'window ends', () async {
      draw();
      clock.advance(const Duration(seconds: 3));
      expect(draw(duration: 280), SharedRoutePostResult.deferred);
      clock.advance(const Duration(seconds: 2));
      expect(draw(duration: 260), SharedRoutePostResult.deferred);
      await pumpEventQueue();
      expect(posted, hasLength(1));
      expect(timers.active, hasLength(1));
      expect(timers.active.single.delay, const Duration(seconds: 7));
      timers.fireFirst();
      await pumpEventQueue();
      expect(posted, hasLength(2));
      expect(posted.last.$2['duration_s'], 260);
      // Past the window a reroute goes at once.
      clock.advance(const Duration(seconds: 11));
      expect(draw(duration: 250), SharedRoutePostResult.sent);
    });

    test('a leg change (or new stops) goes at once', () async {
      draw();
      clock.advance(const Duration(seconds: 1));
      expect(
        draw(leg: SharedRouteLeg.toDropoff, key: 'k2'),
        SharedRoutePostResult.sent,
      );
      clock.advance(const Duration(seconds: 1));
      expect(
        draw(leg: SharedRouteLeg.toDropoff, key: 'k3'),
        SharedRoutePostResult.sent,
      );
      await pumpEventQueue();
      expect(posted.map((p) => p.$2['leg']), [
        'to_pickup',
        'to_dropoff',
        'to_dropoff',
      ]);
    });

    test('a waiting route is dropped when the ride ends', () async {
      draw();
      clock.advance(const Duration(seconds: 2));
      draw(duration: 200);
      sync.cancelPending();
      expect(timers.active, isEmpty);
      await pumpEventQueue();
      expect(posted, hasLength(1));
    });

    test(
      '404 (older server): no more posts for that ride, others go on',
      () async {
        status = 404;
        draw();
        await pumpEventQueue();
        expect(sync.stoppedFor('ride-1'), isTrue);
        clock.advance(const Duration(seconds: 30));
        expect(draw(), SharedRoutePostResult.skipped);
        status = 204;
        expect(draw(ride: 'ride-2'), SharedRoutePostResult.sent);
        await pumpEventQueue();
        expect(posted.map((p) => p.$1.path.split('/')[2]), [
          'ride-1',
          'ride-2',
        ]);
      },
    );

    test('other errors are only logged and posting carries on', () async {
      status = 500;
      draw();
      await pumpEventQueue();
      sync.poster = (Uri u, {Object? body}) async =>
          throw http.ClientException('offline', u);
      clock.advance(const Duration(seconds: 11));
      expect(draw(), SharedRoutePostResult.sent);
      await pumpEventQueue();
      expect(sync.stoppedFor('ride-1'), isFalse);
    });
  });

  group('TrackingService live leg', () {
    setUpAll(installFakeSecureStorage);
    late Wire wire;
    late TrackingService tracking;
    late List<Map<String, dynamic>> shared;
    final original = SharedRouteSync.I;

    setUp(() {
      fakeKeychain.clear();
      SharedPreferences.setMockInitialValues({
        'is_logged_in': true,
        'auth_token': 'access.token.value',
        'refresh_token': 'refresh-1',
        'user_id': 'driver-1',
      });
      Get.reset();
      wire = Wire();
      shared = [];
      MapboxConfig.enableForTests();
      SharedRouteSync.I = SharedRouteSync(
        enabled: () => true,
        poster: (Uri u, {Object? body}) async {
          shared.add(jsonDecode(body as String) as Map<String, dynamic>);
          return http.Response('', 204);
        },
      );
      tracking = Get.put(TrackingService());
    });
    tearDown(() {
      tracking.stopTracking();
      Get.delete<TrackingService>(force: true);
      Get.delete<AuthController>(force: true);
      MapboxConfig.disableForTests();
      SharedRouteSync.I = original;
    });

    List<http.Request> trafficCalls() => wire.requests
        .where((r) => r.url.path.endsWith('/driver-rides/route-traffic'))
        .toList();

    Future<void> drawWith(Responder mapbox) => withServer(
      wire,
      (r) async {
        if (r.url.host == 'api.mapbox.com') return mapbox(r);
        if (r.url.host == 'router.project-osrm.org') return json(_answer());
        return json({'traffic_aware': false});
      },
      () async {
        Get.put(AuthController());
        await Get.find<AuthController>().ready;
        await tracking.debugDrawPickupLeg('ride-9', _origin, _pickup);
        await pumpEventQueue(times: 20);
      },
    );

    test('Mapbox congestion colours the line; Google is not asked; the '
        'route is shared', () async {
      await drawWith((_) => json(_answer(congestion: ['low', 'heavy'])));
      expect(trafficCalls(), isEmpty);
      final colours = MapCacheService().cachedPolylines.map((p) => p.color);
      expect(colours, contains(RouteGradient.jamColor));
      final body = shared.single;
      expect(body['leg'], 'to_pickup');
      expect(body['source'], 'mapbox');
      expect(body['congestion'], ['low', 'heavy']);
    });

    test('an OSRM route falls back to Google\'s route traffic', () async {
      await drawWith((_) => json({'message': 'down'}, 503));
      expect(trafficCalls(), hasLength(1));
      expect(shared.single['source'], 'osrm');
      expect(shared.single['congestion'], isNull);
    });

    test('Mapbox without congestion falls back too', () async {
      await drawWith((_) => json(_answer()));
      expect(trafficCalls(), hasLength(1));
    });

    test('a reroute of the same leg within 10 s waits', () async {
      await drawWith((_) => json(_answer(congestion: ['low', 'low'])));
      await drawWith((_) => json(_answer(congestion: ['low', 'low'])));
      expect(shared, hasLength(1));
    });
  });
}
