// Phase K Item 5 — Smart Routing & U-Turn Avoidance (driver app).
// Backend contract: driver_passenger_api docs/HEADING_MATCHING.md.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
// ignore: depend_on_referenced_packages
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/hos_api.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/smart_routing.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/route_choice_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';

final _now = DateTime.utc(2026, 10, 10, 12);

class _DropoffGeo extends GeolocatorPlatform {
  _DropoffGeo(this.position);

  final Position position;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => position;
}

Position _fix({
  double heading = 90,
  double speed = 10, // m/s
  DateTime? at,
  double lat = 49.2800,
  double lng = -123.1200,
}) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: at ?? _now,
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: heading,
  headingAccuracy: 0,
  speed: speed,
  speedAccuracy: 0,
);

/// One OSRM route; [uturn] adds a mid-route U-turn step.
Map<String, Object> _route(
  double durationS, {
  bool uturn = false,
  int id = 0,
}) => {
  'duration': durationS,
  'distance': durationS * 9,
  'geometry': {
    'coordinates': [
      [-123.1200, 49.2800],
      [-123.1190 + id * 0.0001, 49.2810],
      [-123.1180, 49.2820],
    ],
  },
  'legs': [
    {
      'steps': [
        // A departure / arrival "uturn" modifier is not a manoeuvre.
        {
          'maneuver': {'type': 'depart', 'modifier': 'uturn'},
          'distance': 80,
          'name': 'Pender',
        },
        if (uturn)
          {
            'maneuver': {'type': 'turn', 'modifier': 'uturn'},
            'distance': 60,
            'name': 'Pender',
          },
        {
          'maneuver': {'type': 'turn', 'modifier': 'right'},
          'distance': 120,
          'name': 'Burrard',
        },
        {
          'maneuver': {'type': 'arrive', 'modifier': 'right'},
          'distance': 0,
          'name': '',
        },
      ],
    },
  ],
};

Map<String, Object> _osrm(List<Map<String, Object>> routes) => {
  'code': 'Ok',
  'routes': routes,
  'waypoints': [
    {
      'location': [-123.1200, 49.2800],
    },
    {
      'location': [-123.11805, 49.28205],
    },
  ],
};

void main() {
  const origin = LatLng(49.28, -123.12);
  const pickup = LatLng(49.2821, -123.1181);

  group('OSRM query', () {
    test('smart request: bearings, curb approach, alternatives, one call', () {
      final u = OsrmRouteQuery.build(
        origin: origin,
        destination: pickup,
        heading: 91.6,
      );
      final q = u.query;
      expect(u.toString(), startsWith(OsrmRouteQuery.base));
      expect(u.path, endsWith('/-123.120000,49.280000;-123.118100,49.282100'));
      expect(q, contains('alternatives=true'));
      expect(q, contains('approaches=unrestricted;curb'));
      expect(q, contains('continue_straight=true'));
      expect(q, contains('bearings=92,60;'));
      expect(q, contains('radiuses=50;unlimited'));
      expect(q, contains('steps=true'));
      expect(q, contains('geometries=geojson'));
    });

    test('no meaningful heading: no bearings / radiuses', () {
      final q = OsrmRouteQuery.build(origin: origin, destination: pickup).query;
      expect(q, isNot(contains('bearings')));
      expect(q, isNot(contains('radiuses')));
      expect(q, contains('approaches=unrestricted;curb'));
    });

    test('with stops: one entry per coordinate, no alternatives', () {
      final q = OsrmRouteQuery.build(
        origin: origin,
        waypoints: const [LatLng(49.281, -123.119)],
        destination: pickup,
        heading: 359.7,
      ).query;
      expect(q, isNot(contains('alternatives')));
      expect(q, contains('approaches=unrestricted;curb;curb'));
      expect(q, contains('bearings=0,60;;'));
      expect(q, contains('radiuses=50;unlimited;unlimited'));
    });

    test('plain fallback: no heading / alternatives, still the curb', () {
      final q = OsrmRouteQuery.build(
        origin: origin,
        destination: pickup,
        heading: 90,
        smart: false,
      ).query;
      expect(
        q,
        'overview=full&geometries=geojson&steps=true'
        '&approaches=unrestricted;curb',
      );
    });

    test('only an answered-but-impossible request is retried plain', () {
      expect(
        OsrmRouteQuery.shouldRetryPlain(400, {'code': 'NoSegment'}),
        isTrue,
      );
      expect(OsrmRouteQuery.shouldRetryPlain(200, {'code': 'NoRoute'}), isTrue);
      expect(OsrmRouteQuery.shouldRetryPlain(200, {'code': 'Ok'}), isFalse);
      expect(OsrmRouteQuery.shouldRetryPlain(429, null), isFalse);
      expect(OsrmRouteQuery.shouldRetryPlain(503, null), isFalse);
    });
  });

  group('Mapbox query', () {
    setUp(MapboxConfig.enableForTests);
    tearDown(MapboxConfig.disableForTests);

    test('no token: null, never a request half-built without one', () {
      MapboxConfig.disableForTests();
      expect(
        MapboxRouteQuery.build(origin: origin, destination: pickup),
        isNull,
      );
    });

    test('smart request: same U-turn options as OSRM, plus the token', () {
      final u = MapboxRouteQuery.build(
        origin: origin,
        destination: pickup,
        heading: 91.6,
      )!;
      final q = u.query;
      expect(u.host, 'api.mapbox.com');
      expect(
        u.path,
        '/directions/v5/mapbox/driving-traffic/'
        '-123.120000,49.280000;-123.118100,49.282100',
      );
      expect(q, contains('alternatives=true'));
      expect(q, contains('approaches=unrestricted;curb'));
      expect(q, contains('continue_straight=true'));
      expect(q, contains('bearings=92,60;'));
      expect(q, contains('radiuses=50;unlimited'));
      expect(q, contains('steps=true'));
      expect(q, contains('geometries=geojson'));
      expect(q, contains('access_token=${MapboxConfig.accessToken}'));
    });

    test('more than 3 points: the plain (no live-traffic) profile', () {
      final u = MapboxRouteQuery.build(
        origin: origin,
        waypoints: const [LatLng(49.281, -123.119), LatLng(49.282, -123.118)],
        destination: pickup,
      )!;
      expect(u.path, startsWith('/directions/v5/mapbox/driving/'));
    });

    test('plain fallback: no U-turn options, still the token', () {
      final q = MapboxRouteQuery.build(
        origin: origin,
        destination: pickup,
        heading: 90,
        smart: false,
      ).toString();
      expect(q, isNot(contains('bearings')));
      expect(q, isNot(contains('radiuses')));
      expect(q, isNot(contains('alternatives')));
      expect(q, contains('approaches=unrestricted;curb'));
      expect(q, contains('annotations=congestion'));
      expect(q, contains('access_token='));
    });
  });

  group('routing heading', () {
    test('moving: the latest heading', () {
      expect(RoutingHeading.pick(_fix(heading: 45), null, now: _now), 45);
    });

    test('stationary, no recent movement: none', () {
      expect(RoutingHeading.pick(_fix(speed: 0.5), null, now: _now), isNull);
      expect(RoutingHeading.pick(_fix(heading: -1), null, now: _now), isNull);
    });

    test(
      'stopped at a light: the last moving heading, if close and recent',
      () {
        final moving = _fix(
          heading: 180,
          at: _now.subtract(const Duration(seconds: 30)),
        );
        final stopped = _fix(heading: -1, speed: 0, lat: 49.28005);
        expect(RoutingHeading.pick(stopped, moving, now: _now), 180);
        // Moved off since (≈ 110 m): no longer trusted.
        expect(
          RoutingHeading.pick(_fix(speed: 0, lat: 49.281), moving, now: _now),
          isNull,
        );
        // Too old.
        final old = _fix(
          heading: 180,
          at: _now.subtract(const Duration(minutes: 3)),
        );
        expect(RoutingHeading.pick(stopped, old, now: _now), isNull);
      },
    );
  });

  group('heartbeat payload', () {
    test('heading only when ≥ 0, speed in km/h', () {
      expect(
        PresenceMotion.fields(_fix(heading: 182.54, speed: 10.5), now: _now),
        {'heading': 182.5, 'speed_kmh': 37.8},
      );
      expect(PresenceMotion.fields(_fix(heading: -1, speed: 0), now: _now), {
        'speed_kmh': 0.0,
      });
      expect(
        PresenceMotion.fields(_fix(heading: -1, speed: -1), now: _now),
        isEmpty,
      );
      expect(PresenceMotion.fields(null), isEmpty);
      // A stale fix says nothing about now.
      expect(
        PresenceMotion.fields(
          _fix(at: _now.subtract(const Duration(minutes: 2))),
          now: _now,
        ),
        isEmpty,
      );
    });

    test('presence body keeps lat/lng and adds the motion fields', () {
      expect(
        HosApi.presenceBody(
          49.9,
          -97.1,
          fix: _fix(heading: 10, speed: 2),
          now: _now,
        ),
        {'lat': 49.9, 'lng': -97.1, 'heading': 10.0, 'speed_kmh': 7.2},
      );
      expect(HosApi.presenceBody(49.9, -97.1), {'lat': 49.9, 'lng': -97.1});
    });

    group('on the wire', () {
      setUpAll(installFakeSecureStorage);
      setUp(() {
        fakeKeychain.clear();
        SharedPreferences.setMockInitialValues({
          'is_logged_in': true,
          'auth_token': 'access.token.value',
          'refresh_token': 'refresh-1',
          'user_id': 'driver-1',
        });
        Get.reset();
      });
      tearDown(() {
        HosApi.stopHeartbeat();
        HosApi.latestFix = () => null;
        Get.delete<AuthController>(force: true);
      });

      test('heartbeat and go-online send heading + speed_kmh', () async {
        final wire = Wire();
        HosApi.latestFix = () =>
            _fix(heading: 270, speed: 5, at: DateTime.now());
        await withServer(wire, (_) => json({'ok': true}), () async {
          Get.put(AuthController());
          await Get.find<AuthController>().ready;
          expect(await HosApi.goOnline(49.9, -97.1), isNull);
          HosApi.startHeartbeat(() => 49.91, () => -97.11);
          await pumpEventQueue(times: 20);
          HosApi.stopHeartbeat();
        });
        final online = wire.to('POST /driver-rides/presence/online');
        final beat = wire.to('POST /driver-rides/presence/heartbeat');
        expect(online, hasLength(1));
        expect(wire.bodyOf(online.single), {
          'lat': 49.9,
          'lng': -97.1,
          'heading': 270.0,
          'speed_kmh': 18.0,
        });
        expect(beat, isNotEmpty);
        expect(wire.bodyOf(beat.first), {
          'lat': 49.91,
          'lng': -97.11,
          'heading': 270.0,
          'speed_kmh': 18.0,
        });
      });
    });
  });

  group('U-turn detection across alternatives', () {
    test('fastest needs a U-turn: the quickest one without is offered', () {
      final o = RouteOptions.fromOsrm(
        _osrm([
          _route(320, uturn: true, id: 1),
          _route(300, uturn: true),
          _route(420, id: 2),
          _route(500, id: 3),
        ]),
      )!;
      expect(o.fastest.durationS, 300);
      expect(o.uturnRequired, isTrue);
      expect(o.avoid!.durationS, 420);
      expect(o.extraMinutes, 2);
      expect(o.extraLabel, '+2 min');
      expect(o.offerChoice, isTrue);
      expect(o.routeFor(RouteOption.avoidUturn), same(o.avoid));
      expect(o.snappedTarget, const LatLng(49.28205, -123.11805));
    });

    test('the fastest is picked by duration, not by OSRM\'s order', () {
      final o = RouteOptions.fromOsrm(
        _osrm([_route(300), _route(280, uturn: true)]),
      )!;
      expect(o.fastest.durationS, 280);
      expect(o.avoid!.durationS, 300);
      expect(o.offerChoice, isTrue);
    });

    test('no U-turn on the fastest: nothing to offer', () {
      final plain = RouteOptions.fromOsrm(
        _osrm([_route(300), _route(360, uturn: true)]),
      )!;
      expect(plain.uturnRequired, isFalse);
      expect(plain.avoid, isNull);
      expect(plain.offerChoice, isFalse);
      expect(plain.routeFor(RouteOption.avoidUturn), same(plain.fastest));
    });

    test('every route needs a U-turn, or the detour is too long: no offer', () {
      expect(
        RouteOptions.fromOsrm(_osrm([_route(300, uturn: true)]))!.offerChoice,
        isFalse,
      );
      final far = RouteOptions.fromOsrm(
        _osrm([_route(300, uturn: true), _route(300 + 11 * 60)]),
      )!;
      expect(far.offerChoice, isFalse);
      expect(far.routeFor(RouteOption.avoidUturn), same(far.fastest));
    });

    test('departure / arrival modifiers are not U-turns', () {
      expect(RouteAlternative.routeHasUturn(_route(100)), isFalse);
      expect(RouteAlternative.routeHasUturn(_route(100, uturn: true)), isTrue);
    });

    test('an under-a-minute detour reads "+<1 min"', () {
      final o = RouteOptions.fromOsrm(
        _osrm([_route(300, uturn: true), _route(320)]),
      )!;
      expect(o.extraLabel, '+<1 min');
    });

    test('no routes / an error body: null', () {
      expect(RouteOptions.fromOsrm({'code': 'NoRoute'}), isNull);
      expect(RouteOptions.fromOsrm(null), isNull);
    });
  });

  group('when the preview shows', () {
    final offer = RouteOptions.fromOsrm(
      _osrm([_route(300, uturn: true), _route(400)]),
    )!;
    final noOffer = RouteOptions.fromOsrm(_osrm([_route(300)]))!;

    test('new leg with a U-turn: open, default Fastest', () {
      final d = RouteChoicePlanner.decide(
        options: offer,
        newLeg: true,
        promptOpen: false,
      );
      expect(d.prompt, PromptAction.open);
      expect(d.option, RouteOption.fastest);
    });

    test('new leg: default is the last choice this session', () {
      final d = RouteChoicePlanner.decide(
        options: offer,
        newLeg: true,
        promptOpen: false,
        remembered: RouteOption.avoidUturn,
      );
      expect(d.prompt, PromptAction.open);
      expect(d.option, RouteOption.avoidUturn);
    });

    test('no U-turn: never asks', () {
      for (final newLeg in [true, false]) {
        final d = RouteChoicePlanner.decide(
          options: noOffer,
          newLeg: newLeg,
          promptOpen: false,
          remembered: RouteOption.avoidUturn,
        );
        expect(d.prompt, PromptAction.none);
        expect(d.option, RouteOption.fastest);
      }
      expect(
        RouteChoicePlanner.decide(
          options: noOffer,
          newLeg: false,
          promptOpen: true,
        ).prompt,
        PromptAction.close,
      );
    });

    test('same leg (reroute / GPS refine): no new question', () {
      final d = RouteChoicePlanner.decide(
        options: offer,
        newLeg: false,
        promptOpen: false,
        legChoice: RouteOption.avoidUturn,
      );
      expect(d.prompt, PromptAction.none);
      expect(d.option, RouteOption.avoidUturn);
      final r = RouteChoicePlanner.decide(
        options: offer,
        newLeg: false,
        promptOpen: true,
        promptSelected: RouteOption.avoidUturn,
      );
      expect(r.prompt, PromptAction.refresh);
      expect(r.option, RouteOption.avoidUturn);
    });

    test('session memory resets', () {
      RouteChoiceMemory.remember(RouteOption.avoidUturn);
      expect(RouteChoiceMemory.last, RouteOption.avoidUturn);
      RouteChoiceMemory.reset();
      expect(RouteChoiceMemory.last, isNull);
    });
  });

  group('route-option event', () {
    late List<(Uri, Map<String, dynamic>)> sent;
    late int status;
    late String reply;

    setUp(() {
      sent = [];
      status = 200;
      reply = '{"success": true}';
      RouteOptionLog.resetSession();
      RouteOptionLog.poster = (Uri u, {Object? body}) async {
        sent.add((u, jsonDecode(body as String) as Map<String, dynamic>));
        return http.Response(reply, status);
      };
    });
    tearDown(() {
      RouteOptionLog.poster = null;
      RouteOptionLog.resetSession();
    });

    test('posts the contract body, no coordinates', () async {
      final r = await RouteOptionLog.post(
        'ride-1',
        option: RouteOption.avoidUturn,
        uturnRequired: true,
        extraMinutes: 1.666,
      );
      expect(r, RouteOptionPostResult.recorded);
      expect(
        sent.single.$1.path,
        endsWith('/driver-rides/ride-1/route-option'),
      );
      expect(sent.single.$2, {
        'option': 'avoid_uturn',
        'uturn_required': true,
        'extra_minutes': 1.7,
      });
    });

    test('409 is ignored and posting carries on', () async {
      status = 409;
      reply = '{"detail": {"code": "RIDE_NOT_NAVIGABLE"}}';
      expect(
        await RouteOptionLog.post(
          'r',
          option: RouteOption.fastest,
          uturnRequired: true,
          extraMinutes: 2,
        ),
        RouteOptionPostResult.ignored,
      );
      expect(RouteOptionLog.unsupported, isFalse);
      await RouteOptionLog.post(
        'r',
        option: RouteOption.fastest,
        uturnRequired: true,
        extraMinutes: 2,
      );
      expect(sent, hasLength(2));
    });

    test('an older server (404 route) stops posting for the session', () async {
      status = 404;
      reply = '{"detail": "Not Found"}';
      expect(
        await RouteOptionLog.post(
          'r',
          option: RouteOption.fastest,
          uturnRequired: true,
          extraMinutes: 2,
        ),
        RouteOptionPostResult.unsupported,
      );
      expect(
        await RouteOptionLog.post(
          'r',
          option: RouteOption.fastest,
          uturnRequired: true,
          extraMinutes: 2,
        ),
        RouteOptionPostResult.skipped,
      );
      expect(sent, hasLength(1));
      RouteOptionLog.resetSession(); // sign-out
      status = 200;
      await RouteOptionLog.post(
        'r',
        option: RouteOption.fastest,
        uturnRequired: true,
        extraMinutes: 2,
      );
      expect(sent, hasLength(2));
    });

    test('404 "Ride not found" is not an old server', () async {
      status = 404;
      reply = '{"detail": "Ride not found"}';
      expect(
        await RouteOptionLog.post(
          'r',
          option: RouteOption.fastest,
          uturnRequired: true,
          extraMinutes: 2,
        ),
        RouteOptionPostResult.ignored,
      );
      expect(RouteOptionLog.unsupported, isFalse);
    });

    test('extra minutes are clamped to the contract', () {
      expect(
        RouteOptionLog.body(RouteOption.fastest, false, 400)['extra_minutes'],
        180.0,
      );
      expect(
        RouteOptionLog.body(RouteOption.fastest, false, -99)['extra_minutes'],
        -60.0,
      );
    });
  });

  group('TrackingService preview', () {
    late Wire wire;
    late List<Map<String, Object>> routes;
    late List<(Uri, Map<String, dynamic>)> posted;
    late TrackingService tracking;

    setUp(() {
      Get.reset();
      wire = Wire();
      posted = [];
      RouteChoiceMemory.reset();
      RouteOptionLog.resetSession();
      RouteOptionLog.poster = (Uri u, {Object? body}) async {
        posted.add((u, jsonDecode(body as String) as Map<String, dynamic>));
        return http.Response('{"success": true}', 200);
      };
      tracking = Get.put(TrackingService());
    });
    tearDown(() {
      tracking.stopTracking();
      Get.delete<TrackingService>(force: true);
      RouteOptionLog.poster = null;
      RouteChoiceMemory.reset();
    });

    Future<http.Response> respond(http.Request r) async {
      if (r.url.host == 'router.project-osrm.org') return json(_osrm(routes));
      return json({'detail': 'Not Found'}, 404);
    }

    List<http.Request> osrmCalls() => wire.requests
        .where((r) => r.url.host == 'router.project-osrm.org')
        .toList();

    test('actual pickup and early drop-off use the current GPS fix', () async {
      const actualLocation = LatLng(49.2812, -123.1192);
      tracking.debugSetCurrentPosition(actualLocation);
      GeolocatorPlatform.instance = _DropoffGeo(
        _fix(
          at: DateTime.now(),
          lat: actualLocation.latitude,
          lng: actualLocation.longitude,
        ),
      );

      expect(await tracking.capturePickupAtCurrentLocation(), actualLocation);
      expect(tracking.pickupTarget, [
        actualLocation.latitude,
        actualLocation.longitude,
      ]);
      expect(
        MapCacheService().cachedMarkers
            .singleWhere((m) => m.markerId.value == 'pickup')
            .position,
        actualLocation,
      );

      expect(await tracking.captureDropoffAtCurrentLocation(), actualLocation);
      expect(tracking.dropoffTarget, [
        actualLocation.latitude,
        actualLocation.longitude,
      ]);
      expect(
        MapCacheService().cachedMarkers
            .singleWhere((m) => m.markerId.value == 'destination')
            .position,
        actualLocation,
      );
      MapCacheService().clearPickupMarker();
      MapCacheService().clearDestinationMarker();
    });

    test(
      'fallback positions are not recorded as actual ride locations',
      () async {
        tracking.debugSetCurrentPosition(origin, hasRealFix: false);

        expect(await tracking.capturePickupAtCurrentLocation(), isNull);
        expect(await tracking.captureDropoffAtCurrentLocation(), isNull);
        expect(tracking.pickupTarget, [0.0, 0.0]);
        expect(tracking.dropoffTarget, [0.0, 0.0]);
      },
    );

    test(
      'early drop-off leaves the completed route and actual marker visible',
      () async {
        routes = [_route(300)];
        final booking = BookingModel.fromJson({
          'id': 'ride-early',
          'status': 'ended_early',
          'pickup_lat': 49.2800,
          'pickup_lng': -123.1200,
          'dropoff_lat': 49.2900,
          'dropoff_lng': -123.1100,
          'pickup_address': 'Booked pickup',
          'dropoff_address': 'Actual drop-off',
        });
        const actualDropoff = LatLng(49.2821, -123.1181);

        await withServer(wire, respond, () async {
          await tracking.showCompletedEarlyDropoffRoute(
            booking: booking,
            destination: actualDropoff,
          );
        });

        expect(tracking.currentPhase, 'COMPLETED');
        expect(tracking.isTracking.value, isFalse);
        expect(
          MapCacheService().cachedMarkers
              .singleWhere((m) => m.markerId.value == 'destination')
              .position,
          actualDropoff,
        );
        expect(
          MapCacheService().cachedMarkers
              .singleWhere((m) => m.markerId.value == 'pickup')
              .position,
          const LatLng(49.2800, -123.1200),
        );
        final route = MapCacheService().cachedPolylines.firstWhere(
          (line) => line.polylineId.value.startsWith('tracking_route_'),
        );
        expect(route.points, isNotEmpty);
        final request = osrmCalls().single;
        expect(
          request.url.path,
          contains('-123.118100,49.282100'),
          reason: 'the completed route targets the actual early drop-off',
        );
      },
    );

    test(
      'fastest has a U-turn: one OSRM call, preview opens, tap logs + remembers',
      () async {
        routes = [_route(300, uturn: true), _route(420)];
        await withServer(wire, respond, () async {
          await tracking.debugDrawPickupLeg('ride-1', origin, pickup);
          expect(osrmCalls(), hasLength(1));
          expect(osrmCalls().single.url.query, contains('alternatives=true'));
          final p = tracking.routeChoice.value!;
          expect(p.selected, RouteOption.fastest);
          expect(p.avoidTitle, 'Avoid U-turn · +2 min');
          // Navigation goes to OSRM's routable curb point; the pin is unchanged.
          expect(tracking.debugPickupNav, const LatLng(49.28205, -123.11805));
          expect(
            tracking.currentTarget!.point,
            const LatLng(49.28205, -123.11805),
          );

          tracking.chooseRoute(RouteOption.avoidUturn);
          await pumpEventQueue();
          expect(tracking.routeChoice.value, isNull);
          expect(tracking.routeDurationMin.value, 7); // the 420 s route
          expect(RouteChoiceMemory.last, RouteOption.avoidUturn);
          expect(posted.single.$2, {
            'option': 'avoid_uturn',
            'uturn_required': true,
            'extra_minutes': 2.0,
          });

          // A redraw of the same leg (reroute) never asks again.
          await tracking.debugDrawPickupLeg('ride-1', origin, pickup);
          expect(tracking.routeChoice.value, isNull);
          expect(tracking.routeDurationMin.value, 7);

          // The next ride: asks again, defaulting to the remembered choice.
          await tracking.debugDrawPickupLeg(
            'ride-2',
            origin,
            const LatLng(49.2822, -123.1182),
          );
          expect(tracking.routeChoice.value!.selected, RouteOption.avoidUturn);
          expect(tracking.routeDurationMin.value, 7);
        });
      },
    );

    test('no U-turn on the fastest route: no preview, no event', () async {
      routes = [_route(300), _route(420, uturn: true)];
      await withServer(wire, respond, () async {
        await tracking.debugDrawPickupLeg('ride-1', origin, pickup);
        expect(tracking.routeChoice.value, isNull);
        expect(tracking.routeDurationMin.value, 5);
      });
      expect(posted, isEmpty);
    });

    testWidgets(
      'nobody taps: the highlighted route applies itself and is logged',
      (t) async {
        routes = [_route(300, uturn: true), _route(420)];
        await withServer(
          wire,
          respond,
          () => tracking.debugDrawPickupLeg('ride-1', origin, pickup),
        );
        expect(tracking.routeChoice.value, isNotNull);
        await t.pump(TrackingService.routeChoiceTimeout);
        await t.pump();
        expect(tracking.routeChoice.value, isNull);
        expect(posted.single.$2['option'], 'fastest');
        // Auto-applied is not a choice the driver made: nothing remembered.
        expect(RouteChoiceMemory.last, isNull);
        tracking.stopTracking();
      },
    );

    group('Mapbox-first routing', () {
      setUp(MapboxConfig.enableForTests);
      tearDown(MapboxConfig.disableForTests);

      List<http.Request> mapboxCalls() => wire.requests
          .where((r) => r.url.host == 'api.mapbox.com')
          .toList();

      test('Mapbox answers: drawn from it, OSRM never called', () async {
        routes = [_route(300)];
        Future<http.Response> respondMapboxOk(http.Request r) async {
          if (r.url.host == 'api.mapbox.com') return json(_osrm(routes));
          return json({'detail': 'should not be called'}, 500);
        }

        await withServer(wire, respondMapboxOk, () async {
          await tracking.debugDrawPickupLeg('ride-1', origin, pickup);
        });
        expect(mapboxCalls(), hasLength(1));
        expect(osrmCalls(), isEmpty);
        expect(tracking.routeDurationMin.value, 5); // the 300 s route
      });

      test(
        'Mapbox fails (server error): falls back to OSRM, same route drawn',
        () async {
          routes = [_route(300)];
          Future<http.Response> respondMapboxDown(http.Request r) async {
            if (r.url.host == 'api.mapbox.com') {
              return json({'message': 'boom'}, 500);
            }
            return respond(r); // OSRM as scripted above
          }

          await withServer(wire, respondMapboxDown, () async {
            await tracking.debugDrawPickupLeg('ride-1', origin, pickup);
          });
          expect(mapboxCalls(), hasLength(1));
          expect(osrmCalls(), hasLength(1));
          expect(tracking.routeDurationMin.value, 5);
        },
      );

      test(
        'Mapbox has no route for these stops: one plain retry, then OSRM',
        () async {
          routes = [_route(300)];
          Future<http.Response> respondMapboxNoRoute(http.Request r) async {
            if (r.url.host == 'api.mapbox.com') {
              return json({'code': 'NoRoute', 'routes': []});
            }
            return respond(r);
          }

          await withServer(wire, respondMapboxNoRoute, () async {
            await tracking.debugDrawPickupLeg('ride-1', origin, pickup);
          });
          // The smart request, then a plain retry (NoRoute is worth one),
          // both empty — then OSRM.
          expect(mapboxCalls(), hasLength(2));
          expect(osrmCalls(), hasLength(1));
          expect(tracking.routeDurationMin.value, 5);
        },
      );

      test('no token: OSRM only, Mapbox never attempted', () async {
        MapboxConfig.disableForTests();
        routes = [_route(300)];
        await withServer(wire, respond, () async {
          await tracking.debugDrawPickupLeg('ride-1', origin, pickup);
        });
        expect(mapboxCalls(), isEmpty);
        expect(osrmCalls(), hasLength(1));
        expect(tracking.routeDurationMin.value, 5);
      });
    });
  });

  group('RouteChoiceCard', () {
    setUpAll(() => AppTypography.useGoogleFonts = false);
    tearDownAll(() => AppTypography.useGoogleFonts = true);

    final options = RouteOptions.fromOsrm(
      _osrm([_route(300, uturn: true), _route(420)]),
    )!;

    Future<void> pump(
      WidgetTester t,
      double width,
      ValueChanged<RouteOption> onChoose, {
      double textScale = 1,
    }) async {
      t.view.physicalSize = Size(width, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 700),
              textScaler: TextScaler.linear(textScale),
            ),
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: RouteChoiceCard(
                    prompt: RouteChoicePrompt(
                      legKey: 'k',
                      options: options,
                      selected: RouteOption.fastest,
                    ),
                    onChoose: onChoose,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
    }

    testWidgets('shows both options; a tap picks one', (t) async {
      RouteOption? picked;
      await pump(t, 390, (o) => picked = o);
      expect(find.text('Fastest · U-turn required'), findsOneWidget);
      expect(find.text('Avoid U-turn · +2 min'), findsOneWidget);
      expect(find.text('5 min'), findsOneWidget);
      expect(find.text('7 min'), findsOneWidget);
      await t.tap(find.byKey(const Key('route-choice-avoid')));
      expect(picked, RouteOption.avoidUturn);
      await t.tap(find.byKey(const Key('route-choice-fastest')));
      expect(picked, RouteOption.fastest);
    });

    testWidgets('fits a 320 px phone, also with large text', (t) async {
      await pump(t, 320, (_) {});
      expect(t.takeException(), isNull);
      await pump(t, 320, (_) {}, textScale: 1.3);
      expect(t.takeException(), isNull);
    });
  });
}
