// Driver camera shake (2026-12-16): the follow camera was a 50 ms Mapbox
// easeTo per tick, which eases OUT (fast, then slowing to a stop), so the map's
// speed pulsed 20 times a second; and a late GPS fix stopped the car (and the
// map) dead at its target until the fix came. Now the car and camera are
// placed together at ~60 fps with time-based eases, and a late fix coasts
// (since 2026-12-16 via LiveCarSmoother).
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('time-based eases', () {
    test('a 50 ms tick closes the tuned share', () {
      expect(MapCacheService.easeShareFor(0.12, 0.05), closeTo(0.12, 1e-9));
    });

    test('three 16.7 ms ticks close what one 50 ms tick did', () {
      final one = MapCacheService.easeShareFor(0.12, 0.05 / 3);
      final left = (1 - one) * (1 - one) * (1 - one);
      expect(1 - left, closeTo(0.12, 1e-9));
    });

    test('a long stall counts as 100 ms, not a jump to the target', () {
      expect(
        MapCacheService.easeShareFor(0.12, 2.0),
        closeTo(MapCacheService.easeShareFor(0.12, 0.1), 1e-12),
      );
      expect(MapCacheService.easeShareFor(0.12, 0), 0);
    });
  });

  group('a late fix', () {
    test(
      'the car rolls on past the last fix, then stops',
      () async {
        final cache = MapCacheService();
        addTearDown(cache.stopCarAnimation);
        const lat = 49.8875;
        const a = LatLng(lat, -97.1600);
        const b = LatLng(lat, -97.15979); // ~15 m east

        await cache.glideCarToExactLocation(a, heading: 90, speedMps: 15);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await cache.glideCarToExactLocation(b, heading: 90, speedMps: 15);

        // The next fix is late: the car is still moving on, east of b.
        await Future<void>.delayed(const Duration(milliseconds: 900));
        expect(
          cache.isCarGliding,
          isTrue,
          reason: 'the car stopped dead on a late fix',
        );
        final at = cache.cachedLocation!.longitude;
        expect(at, greaterThan(b.longitude));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(cache.cachedLocation!.longitude, greaterThan(at));

        // No fix at all: stopped, a few metres on, not off down the road.
        await Future<void>.delayed(const Duration(milliseconds: 2500));
        expect(cache.isCarGliding, isFalse);
        final end = cache.cachedLocation!;
        final past = Geolocator.distanceBetween(
          b.latitude,
          b.longitude,
          end.latitude,
          end.longitude,
        );
        // 15 m/s held for 2.5 fix intervals (1.25 s: one skipped fix must
        // not show), then a 1.5 s slow-down: about 30 m on at most.
        expect(past, greaterThan(1));
        expect(past, lessThan(35));
      },
      timeout: const Timeout(Duration(seconds: 20)),
    );
  });
}
