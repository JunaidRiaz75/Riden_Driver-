// P7 repro: with location services off (or permission denied, or the first
// fix failing), MapCacheService invents a San Francisco fix and exposes it
// through cachedLocation as if it were real.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('no GPS -> cachedLocation stays null instead of a made-up fix',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('flutter.baseflow.com/geolocator'), (c) async {
      if (c.method == 'isLocationServiceEnabled') return false; // GPS off
      return null;
    });
    final cache = MapCacheService();
    await cache.initializeMapCache();
    // Consumers (driver_sos last-resort fix, HOS go-online, car_bridge
    // openDuty, booking_controller request route) treat non-null as real.
    expect(cache.cachedLocation, isNull,
        reason: 'got ${cache.cachedLocation} (initialized=${cache.isLocationInitialized})');
  });

  test('the camera default is a Riden market, not San Francisco', () {
    const c = MapCacheService.cameraFallback;
    expect(c.latitude, closeTo(49.28, 0.05)); // Vancouver
    expect(c.longitude, closeTo(-123.12, 0.05));
    expect(MapCacheService().isLocationInitialized, isFalse);
  });
}
