// Live GPS glide (2026-11-29): the driver's car glides from the raw fix
// instead of hopping a fix behind it. Since 2026-12-16 the motion comes from
// LiveCarSmoother (test/live_car_smoother_test.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';

double _m(LatLng a, LatLng b) => Geolocator.distanceBetween(
  a.latitude,
  a.longitude,
  b.latitude,
  b.longitude,
);

void main() {
  const fix = LatLng(49.054, -122.784);

  test('live fixes glide instead of jumping onto the fix', () async {
    final m = MapCacheService();
    await m.setDriverCarMarkerAtExactLocation(fix, heading: 0);
    Marker car() =>
        m.cachedMarkers.firstWhere((x) => x.markerId.value == 'driver_car');
    const next = LatLng(49.05409, -122.784); // ~10 m north
    await m.glideCarToExactLocation(next, heading: 0, speedMps: 10);
    expect(car().position, fix, reason: 'nothing moves until the next tick');
    await Future<void>.delayed(const Duration(milliseconds: 260));
    final mid = car().position;
    expect(mid.latitude, greaterThan(fix.latitude));
    expect(_m(fix, mid), lessThan(_m(fix, next) + 3));
    m.stopCarAnimation();
  });

  test('a jump over 80 m is placed, not glided', () async {
    final m = MapCacheService();
    await m.setDriverCarMarkerAtExactLocation(fix, heading: 0);
    const far = LatLng(49.056, -122.784); // ~220 m
    await m.glideCarToExactLocation(far, heading: 0, speedMps: 10);
    expect(
      m.cachedMarkers
          .firstWhere((x) => x.markerId.value == 'driver_car')
          .position,
      far,
    );
  });

  test('gliding along a route moves the route progress with the car',
      () async {
    // Regression (2026-12-01): raw-fix gliding left the follower's progress
    // where the route was drawn, so the trimmed line, turn banner and stop
    // ETA froze between reroutes.
    final m = MapCacheService();
    const route = [
      LatLng(49.0540, -122.784),
      LatLng(49.0560, -122.784), // ~220 m north
    ];
    await m.setDriverCarMarkerAtExactLocation(route.first, heading: 0);
    m.setRouteForCar(route);
    final start = m.carRouteProgress;
    final before = m.remainingCarRoutePoints()!;
    var at = route.first;
    for (var i = 0; i < 3; i++) {
      at = LatLng(at.latitude + 0.00009, at.longitude); // ~10 m north
      await m.glideCarToExactLocation(at, heading: 0, speedMps: 10);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
    }
    expect(m.carRouteProgress, greaterThan(start + 20));
    final after = m.remainingCarRoutePoints()!;
    expect(_m(after.first, route.last), lessThan(_m(before.first, route.last) - 20),
        reason: 'the drawn line starts at the car, not where it was drawn');
    m.stopCarAnimation();
  });

  test('GPS jitter a little behind never pulls the progress back', () async {
    final m = MapCacheService();
    const route = [LatLng(49.0540, -122.784), LatLng(49.0560, -122.784)];
    const ahead = LatLng(49.0545, -122.784); // ~55 m along
    await m.setDriverCarMarkerAtExactLocation(ahead, heading: 0);
    m.setRouteForCar(route);
    final p0 = m.carRouteProgress;
    await m.glideCarToExactLocation(const LatLng(49.05445, -122.784),
        heading: 0, speedMps: 0.2); // ~5 m behind, parked
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(m.carRouteProgress, greaterThanOrEqualTo(p0));
    m.stopCarAnimation();
  });
}
