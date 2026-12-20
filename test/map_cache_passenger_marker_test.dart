import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'passenger person marker only appears when separate from pickup',
    () async {
      final mapCache = MapCacheService();
      const pickup = LatLng(31.5, 74.3);

      await mapCache.setPickupMarker(pickup);
      await mapCache.setPassengerMarker(const LatLng(31.501, 74.3));
      expect(
        mapCache.cachedMarkers.where((m) => m.markerId.value == 'passenger'),
        hasLength(1),
      );

      await mapCache.setPassengerMarker(const LatLng(31.5001, 74.3));
      expect(
        mapCache.cachedMarkers.where((m) => m.markerId.value == 'passenger'),
        isEmpty,
      );

      mapCache.clearPickupMarker();
      await mapCache.setPassengerMarker(const LatLng(31.501, 74.3));
      expect(
        mapCache.cachedMarkers.where((m) => m.markerId.value == 'passenger'),
        isEmpty,
      );
      mapCache.clearPassengerMarker();
    },
  );

  test('pickup and destination markers expose their actual address', () async {
    final mapCache = MapCacheService();
    const pickup = LatLng(31.5, 74.3);
    const destination = LatLng(31.6, 74.4);

    await mapCache.setPickupMarker(
      pickup,
      title: 'Actual pickup',
      address: '1 Pickup Street',
    );
    mapCache.setDestinationMarker(
      destination,
      title: 'Actual drop-off',
      address: '2 Drop-off Street',
    );

    final pickupMarker = mapCache.cachedMarkers.singleWhere(
      (m) => m.markerId.value == 'pickup',
    );
    final destinationMarker = mapCache.cachedMarkers.singleWhere(
      (m) => m.markerId.value == 'destination',
    );
    expect(pickupMarker.position, pickup);
    expect(pickupMarker.infoWindow.title, 'Actual pickup');
    expect(pickupMarker.infoWindow.snippet, '1 Pickup Street');
    expect(destinationMarker.position, destination);
    expect(destinationMarker.infoWindow.title, 'Actual drop-off');
    expect(destinationMarker.infoWindow.snippet, '2 Drop-off Street');

    mapCache.clearPickupMarker();
    mapCache.clearDestinationMarker();
  });
}
