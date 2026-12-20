import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a free map auto-recenters after a multi-touch gesture ends', () async {
    final map = MapCacheService();
    map.updateLocation(const LatLng(49.8875, -97.1600));
    map.setFollowCarCamera(false);

    map.beginMultiTouch();
    map.endMultiTouch();

    expect(map.cameraMode, CarCameraMode.free);
    await Future<void>.delayed(const Duration(seconds: 8, milliseconds: 100));
    expect(map.cameraMode, isNot(CarCameraMode.free));
  }, timeout: const Timeout(Duration(seconds: 15)));
}
