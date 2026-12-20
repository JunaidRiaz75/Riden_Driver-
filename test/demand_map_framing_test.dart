// Demand map (2026-11-29): opens on the driver, not Winnipeg. With no zones
// it frames ~25 km around them; with zones (2026-12-16 hexagons) the zones
// and the driver closely, widened to take in any zone further out.
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/models/demand_zone.dart';
import 'package:riden_driver_app/screens/demand_map/demand_map_screen.dart';

DemandZone _zone(double lat, double lng, int radiusM) => DemandZone(
      zoneId: 'z',
      zoneName: 'Zone',
      centreLat: lat,
      centreLng: lng,
      radiusM: radiusM,
      demandLevel: 'high',
      surgeMultiplier: 1.5,
      openRequests: 3,
      activeDrivers: 1,
      colourHex: '#FF0000',
    );

void main() {
  const surrey = LatLng(49.054, -122.784);

  test('no zones: about 25 km on every side of the driver', () {
    final b = DemandMapScreenFraming.bounds(surrey, const []);
    expect(b.northeast.latitude - surrey.latitude, closeTo(25 / 111, 1e-6));
    expect(surrey.latitude - b.southwest.latitude, closeTo(25 / 111, 1e-6));
    // Longitude degrees are shorter at 49°: wider in degrees, same km.
    expect(b.northeast.longitude - surrey.longitude, greaterThan(25 / 111));
    expect(b.northeast.longitude - surrey.longitude, closeTo(0.343, 0.002));
  });

  test('a zone further out widens the frame to include it', () {
    final far = _zone(49.40, -122.784, 2000); // ~38 km north
    final b = DemandMapScreenFraming.bounds(surrey, [far]);
    expect(b.northeast.latitude, closeTo(49.40 + 2000 / 111000, 1e-6));
    expect(b.southwest.latitude,
        closeTo(surrey.latitude - DemandMapScreenFraming.zonePadKm / 111, 1e-6));
  });

  test('with zones: the zones and the driver, closely (2026-12-16 hexagons)', () {
    final near = _zone(49.06, -122.79, 1500);
    final b = DemandMapScreenFraming.bounds(surrey, [near]);
    final pad = DemandMapScreenFraming.zonePadKm / 111;
    expect(b.northeast.latitude, closeTo(49.06 + 1500 / 111000, 1e-6));
    expect(b.southwest.latitude, closeTo(surrey.latitude - pad, 1e-6));
    expect(b.northeast.latitude - b.southwest.latitude, lessThan(0.1));
  });

  test('a zone with no position does not shrink the empty-map frame', () {
    final b = DemandMapScreenFraming.bounds(surrey, [_zone(0, 0, 800)]);
    expect(b.northeast.latitude - surrey.latitude, closeTo(25 / 111, 1e-6));
  });
}
