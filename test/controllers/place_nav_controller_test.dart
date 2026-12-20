import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart';

import 'package:riden_driver_app/controllers/place_nav_controller.dart';

class FakeMap implements PlaceNavMap {
  int begins = 0;
  final shown = <List<LatLng>>[];
  final clears = <({bool restoreCamera, bool keepMarker})>[];

  @override
  void begin() => begins++;

  @override
  void show(List<LatLng> route, LatLng destination) => shown.add(route);
  final List<List<LatLng>> carRoutes = [];
  @override
  void carRoute(List<LatLng> route) => carRoutes.add(route);

  @override
  void clear({required bool restoreCamera, required bool keepMarker}) =>
      clears.add((restoreCamera: restoreCamera, keepMarker: keepMarker));
}

/// A straight north-south road in Winnipeg, ~2.2 km long.
const _start = LatLng(49.8800, -97.1400);
const _end = LatLng(49.9000, -97.1400);
const _target = PlaceNavTarget(name: 'The Forks', lat: 49.9000, lng: -97.1400);

void main() {
  late LatLng? pos;
  late bool activeRide;
  late bool pendingOffer;
  late FakeMap map;
  late int routeCalls;
  late PlaceNavController nav;

  PlaceNavController build({PlaceRouteFetcher? fetch}) => PlaceNavController(
    positionOf: () => pos,
    hasActiveRide: () => activeRide,
    hasPendingOffer: () => pendingOffer,
    map: map,
    autoTick: false,
    bindToApp: false,
    fetchRoute:
        fetch ??
        (from, to) async {
          routeCalls++;
          return PlaceRoute(
            points: [
              from,
              LatLng((from.latitude + to.latitude) / 2, from.longitude),
              to,
            ],
            distanceM: 2224,
            durationS: 300,
          );
        },
  );

  setUp(() {
    pos = _start;
    activeRide = false;
    pendingOffer = false;
    map = FakeMap();
    routeCalls = 0;
    nav = build();
  });

  test('start: navigation is on with route, distance and ETA', () async {
    final r = await nav.start(_target);
    expect(r, PlaceNavStart.started);
    expect(nav.isActive, isTrue);
    expect(map.begins, 1);
    await nav.pendingRoute;
    expect(routeCalls, 1);
    expect(nav.hasRoute.value, isTrue);
    expect(nav.remainingM.value, closeTo(2224, 30));
    expect(nav.etaSec.value, closeTo(300, 5));
    expect(map.shown.last.length, greaterThanOrEqualTo(2));
  });

  test('the road route is handed to the car, so it is drawn on the line',
      () async {
    await nav.start(_target);
    await nav.pendingRoute;
    expect(map.carRoutes.last.length, 3);
    expect(map.carRoutes.last.first, _start);
  });

  test('progress along the route lowers distance and ETA', () async {
    await nav.start(_target);
    await nav.pendingRoute;
    pos = const LatLng(49.8900, -97.1400); // halfway
    nav.tick();
    expect(nav.remainingM.value, closeTo(1112, 30));
    expect(nav.etaSec.value, closeTo(150, 5));
  });

  test('within 50 m of the place: arrived, map cleared, note shown', () async {
    await nav.start(_target);
    await nav.pendingRoute;
    pos = const LatLng(49.8997, -97.1400); // ~33 m short
    nav.tick();
    expect(nav.isActive, isFalse);
    expect(nav.lastEnd.value, PlaceNavEnd.arrived);
    expect(nav.arrived.value?.name, 'The Forks');
    expect(map.clears.single.restoreCamera, isTrue);
    nav.dismissArrived();
    expect(nav.arrived.value, isNull);
  });

  test('a road route that stops short: the distance runs on to the place', () async {
    // The road network ends ~500 m before the place (an airport service road).
    const roadEnd = LatLng(49.8955, -97.1400);
    nav = build(
      fetch: (from, to) async => PlaceRoute(
        points: [from, roadEnd],
        distanceM: 1724,
        durationS: 240,
      ),
    );
    await nav.start(_target);
    await nav.pendingRoute;
    expect(nav.remainingM.value, closeTo(2224, 30));
    pos = roadEnd; // where the line stops
    nav.tick();
    expect(nav.isActive, isTrue, reason: 'not arrived at the line\'s end');
    expect(nav.remainingM.value, closeTo(500, 10));
    pos = const LatLng(49.8980, -97.1400); // on towards the place
    nav.tick();
    expect(nav.remainingM.value, closeTo(222, 10));
    pos = const LatLng(49.8997, -97.1400);
    nav.tick();
    expect(nav.lastEnd.value, PlaceNavEnd.arrived);
  });

  test('End navigation by the driver clears the map', () async {
    await nav.start(_target);
    nav.end(PlaceNavEnd.user);
    expect(nav.isActive, isFalse);
    expect(nav.arrived.value, isNull);
    expect(map.clears.single.restoreCamera, isTrue);
    expect(map.clears.single.keepMarker, isFalse);
  });

  test('cannot start during an active ride', () async {
    activeRide = true;
    final r = await nav.start(_target);
    expect(r, PlaceNavStart.blockedByRide);
    expect(nav.isActive, isFalse);
    expect(map.begins, 0);
    expect(routeCalls, 0);
  });

  test('cannot start without a position', () async {
    pos = null;
    expect(await nav.start(_target), PlaceNavStart.noLocation);
    expect(nav.isActive, isFalse);
  });

  test('an offer pauses drawing; declining it resumes', () async {
    await nav.start(_target);
    await nav.pendingRoute;
    final drawn = map.shown.length;
    pendingOffer = true;
    nav.tick();
    expect(nav.paused.value, isTrue);
    expect(
      nav.isActive,
      isTrue,
      reason: 'target is kept while the offer shows',
    );
    expect(map.shown.length, drawn, reason: 'the offer preview owns the map');
    pendingOffer = false; // declined / expired
    nav.tick();
    expect(nav.paused.value, isFalse);
    expect(map.shown.length, drawn + 1);
  });

  test(
    'accepting a ride cancels navigation and leaves the map to the ride',
    () async {
      await nav.start(_target);
      await nav.pendingRoute;
      pendingOffer = true;
      nav.tick();
      activeRide = true; // accepted: booking active / TrackingService tracking
      pendingOffer = false;
      nav.syncRideState();
      expect(nav.isActive, isFalse);
      expect(nav.lastEnd.value, PlaceNavEnd.rideAccepted);
      expect(
        map.clears,
        isEmpty,
        reason: 'TrackingService owns the polylines now',
      );
      expect(nav.arrived.value, isNull);
    },
  );

  test('a ride noticed on a tick also cancels navigation', () async {
    await nav.start(_target);
    activeRide = true;
    nav.tick();
    expect(nav.isActive, isFalse);
    expect(nav.lastEnd.value, PlaceNavEnd.rideAccepted);
  });

  test('a route arriving after navigation ended is ignored', () async {
    final pending = Completer<PlaceRoute?>();
    nav = build(fetch: (_, _) => pending.future);
    await nav.start(_target);
    nav.end(PlaceNavEnd.user);
    pending.complete(
      const PlaceRoute(points: [_start, _end], distanceM: 1, durationS: 1),
    );
    await nav.pendingRoute;
    expect(nav.isActive, isFalse);
    expect(nav.hasRoute.value, isFalse);
  });

  test(
    'routing failure: straight-line distance, no ETA, still navigating',
    () async {
      nav = build(fetch: (_, _) async => null);
      await nav.start(_target);
      await nav.pendingRoute;
      expect(nav.isActive, isTrue);
      expect(nav.hasRoute.value, isFalse);
      expect(nav.remainingM.value, closeTo(2224, 30));
      expect(nav.etaSec.value, isNull);
    },
  );

  test('starting a new place replaces the old one', () async {
    await nav.start(_target);
    await nav.start(
      const PlaceNavTarget(name: 'Airport', lat: 49.91, lng: -97.24),
    );
    expect(nav.target.value?.name, 'Airport');
    expect(nav.isActive, isTrue);
  });
}
