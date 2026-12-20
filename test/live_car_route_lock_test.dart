// 2026-12-16 owner: "it should be locked to the route and go smoothly
// without shaking". On a route the live car is drawn ON the line
// (RouteCarLock): GPS noise either side of the road never shows. A driver who
// really leaves the route is followed off it, and slides back onto the line
// when they rejoin it.
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';

const _lng = -122.784;
const _route = [LatLng(49.0540, _lng), LatLng(49.0580, _lng)]; // ~445 m north
const _degLat = 1 / 111320.0;

/// Metres east of the (north-running) route line.
double _east(LatLng p) => Geolocator.distanceBetween(
      p.latitude,
      _lng,
      p.latitude,
      p.longitude,
    ) *
    (p.longitude >= _lng ? 1 : -1);

LatLng _at(double northM, double eastM) => LatLng(
      49.0540 + northM * _degLat,
      _lng + eastM * _degLat / 0.6558, // cos(49.054°)
    );

void main() {
  late MapCacheService m;
  LatLng car() => m.cachedMarkers
      .firstWhere((x) => x.markerId.value == 'driver_car')
      .position;

  setUp(() async {
    m = MapCacheService();
    await m.setDriverCarMarkerAtExactLocation(_route.first, heading: 0);
    m.setRouteForCar(_route);
  });

  tearDown(() {
    m.stopCarAnimation();
    m.setRouteForCar(const []);
  });

  test('GPS weaving either side of the road: the car stays on the line',
      () async {
    final drawn = <LatLng>[];
    // 10 m/s north, fixes every 0.5 s, each 6 m east or west of the road.
    for (var i = 1; i <= 8; i++) {
      await m.glideCarToExactLocation(
        _at(5.0 * i, i.isEven ? 6 : -6),
        heading: 0,
        speedMps: 10,
        accuracyM: 8,
      );
      for (var k = 0; k < 5; k++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        drawn.add(car());
      }
    }
    for (final p in drawn) {
      expect(_east(p).abs(), lessThan(0.3), reason: 'off the line: $p');
    }
    // It moved north the whole time, never back.
    for (var i = 1; i < drawn.length; i++) {
      expect(drawn[i].latitude, greaterThanOrEqualTo(drawn[i - 1].latitude));
    }
    expect(m.carRouteProgress, greaterThan(25));
  });

  test('a driver who leaves the route is followed off it', () async {
    await m.glideCarToExactLocation(_at(5, 0), heading: 0, speedMps: 10);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    // Turned off: 50 m east of the line, still going.
    for (var i = 0; i < 3; i++) {
      await m.glideCarToExactLocation(_at(10, 20.0 + 15 * i),
          heading: 90, speedMps: 10, accuracyM: 5);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(_east(car()), greaterThan(25), reason: 'drawn where the driver is');
  });

  test('one stray fix off the road does not pull the car off the line',
      () async {
    await m.glideCarToExactLocation(_at(5, 0), heading: 0, speedMps: 10);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await m.glideCarToExactLocation(_at(10, 45), heading: 0, speedMps: 10);
    for (var k = 0; k < 5; k++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(_east(car()).abs(), lessThan(0.3));
    }
  });

  test('rejoining the route slides onto the line, no sideways hop', () async {
    // Drawn 12 m beside the road (it had been off the route).
    await m.setDriverCarMarkerAtExactLocation(_at(5, 12), heading: 0);
    final path = <LatLng>[car()];
    for (var i = 1; i <= 4; i++) {
      await m.glideCarToExactLocation(_at(5.0 + 5 * i, 0),
          heading: 0, speedMps: 10, accuracyM: 5);
      for (var k = 0; k < 10; k++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        path.add(car());
      }
    }
    for (var i = 1; i < path.length; i++) {
      final sideways = (_east(path[i]) - _east(path[i - 1])).abs();
      expect(sideways, lessThan(2.5), reason: 'hop at step $i');
    }
    expect(_east(path.last).abs(), lessThan(0.3), reason: 'on the line now');
  });

  test('a new route (reroute) does not stop a moving car', () async {
    await m.glideCarToExactLocation(_at(5, 0), heading: 0, speedMps: 10);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    m.setRouteForCar(_route);
    expect(m.isCarGliding, isTrue);
    final before = car();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(car().latitude, greaterThan(before.latitude));
  });
}
