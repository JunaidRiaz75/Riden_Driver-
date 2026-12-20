// Follow camera froze after Go Online (2026-12-15): the on-duty location
// stream (LocationController) re-placed the car on every fix with
// setDriverCarMarkerAtExactLocation, which stops the car glide. The glide's
// ticks are what move the follow camera, so after a Go Online tap (this
// listener then runs after the map view's) the map stood still while the car
// hopped off the screen. The on-duty stream must leave the car to the map
// view / TrackingService glide.
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';

Position _pos(LatLng p, {double heading = 90, double speed = 10}) => Position(
  latitude: p.latitude,
  longitude: p.longitude,
  timestamp: DateTime.now(),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: heading,
  headingAccuracy: 0,
  speed: speed,
  speedAccuracy: 0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'an on-duty fix keeps the live glide (and its camera) running',
    () async {
      final cache = MapCacheService();
      addTearDown(cache.stopCarAnimation);
      const a = LatLng(49.8875, -97.1600);
      const b = LatLng(49.8875, -97.1598); // ~15 m east

      // The map view's listener: first fix places the car, the next glides.
      await cache.glideCarToExactLocation(a, heading: 90, speedMps: 10);
      await cache.glideCarToExactLocation(b, heading: 90, speedMps: 10);
      expect(cache.isCarGliding, isTrue);

      // The same fix reaches the on-duty stream's listener afterwards.
      final controller = LocationController();
      controller.onStreamFix(_pos(b));

      expect(
        cache.isCarGliding,
        isTrue,
        reason: 'stopping the glide freezes the follow camera',
      );
      expect(controller.currentPosition?.latitude, b.latitude);
      expect(cache.cachedLocation, b);
    },
  );
}
