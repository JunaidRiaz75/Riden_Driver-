// QA repro: navigation started while an offer is on screen never switches the
// home map into follow / heading-up mode once the offer goes.
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/controllers/place_nav_controller.dart';

class _Map implements PlaceNavMap {
  final calls = <String>[];
  @override
  void begin() => calls.add('begin');
  @override
  void show(List<LatLng> route, LatLng destination) => calls.add('show');
  @override
  void carRoute(List<LatLng> route) {}
  @override
  void clear({required bool restoreCamera, required bool keepMarker}) =>
      calls.add('clear');
}

void main() {
  test('begin() runs once the offer that paused navigation is gone', () async {
    var offer = true;
    final map = _Map();
    final nav = PlaceNavController(
      positionOf: () => const LatLng(49.28, -123.12),
      fetchRoute: (a, b) async => null,
      hasActiveRide: () => false,
      hasPendingOffer: () => offer,
      map: map,
      autoTick: false,
      bindToApp: false,
    );
    await nav.start(const PlaceNavTarget(name: 'X', lat: 49.30, lng: -123.10));
    expect(nav.paused.value, true);
    offer = false; // driver declined the offer
    nav.tick();
    expect(map.calls, contains('show'));
    expect(map.calls, contains('begin'));
  });
}
