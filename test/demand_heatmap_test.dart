import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/demand_zone.dart';
import 'package:riden_driver_app/services/demand_heatmap_service.dart';

/// The home-map heatmap is drawn from GET /drivers/demand-map zones only.
void main() {
  DemandZone zone(String id, {int open = 3, String level = 'HIGH', int radius = 800}) =>
      DemandZone.fromJson({
        'zone_id': id,
        'zone_name': id,
        'centre_lat': 49.8951,
        'centre_lng': -97.1384,
        'radius_m': radius,
        'demand_level': level,
        'surge_multiplier': 1.0,
        'open_requests': open,
        'active_drivers': 1,
        'colour_hex': '#EF4444',
      });

  test('no zones, or no open requests, draws nothing', () {
    expect(DemandHeatmapService.pointsFromZones(const []), isEmpty);
    expect(DemandHeatmapService.pointsFromZones([zone('a', open: 0)]), isEmpty);
  });

  test('a zone becomes a disc inside its radius, hottest at the centre', () {
    final pts = DemandHeatmapService.pointsFromZones([zone('a', radius: 1000)]);
    expect(pts, isNotEmpty);
    expect(pts.first.weight, DemandHeatmapService.levelWeight('HIGH'));
    for (final p in pts) {
      final dLat = (p.point.latitude - 49.8951) * 111.32;
      expect(dLat.abs(), lessThanOrEqualTo(1.0));
      expect(p.weight, lessThanOrEqualTo(pts.first.weight));
      expect(p.weight, greaterThan(0));
    }
  });

  test('higher demand levels weigh more', () {
    expect(DemandHeatmapService.levelWeight('VERY_HIGH'),
        greaterThan(DemandHeatmapService.levelWeight('HIGH')));
    expect(DemandHeatmapService.levelWeight('MEDIUM'),
        greaterThan(DemandHeatmapService.levelWeight('LOW')));
  });

  test('the same feed always draws the same points (no randomness)', () {
    final a = DemandHeatmapService.pointsFromZones([zone('a'), zone('b', level: 'LOW')]);
    final b = DemandHeatmapService.pointsFromZones([zone('a'), zone('b', level: 'LOW')]);
    expect(a.map((p) => '${p.point.latitude},${p.point.longitude},${p.weight}'),
        b.map((p) => '${p.point.latitude},${p.point.longitude},${p.weight}'));
  });
}
