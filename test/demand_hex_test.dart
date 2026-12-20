// 2026-12-16 owner: the demand map shows hexagons coloured by demand and
// Thrust, with 1–3 Thrust bolts per hotspot (1 quiet, 3 busy), no labels.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/models/demand_zone.dart';
import 'package:riden_driver_app/screens/demand_map/demand_hex.dart';

DemandZone _zone(String name, double lat, double lng, int radius,
        {String level = 'LOW', double m = 1.0, int req = 0}) =>
    DemandZone(
      zoneId: name,
      zoneName: name,
      centreLat: lat,
      centreLng: lng,
      radiusM: radius,
      demandLevel: level,
      surgeMultiplier: m,
      openRequests: req,
      activeDrivers: 1,
      colourHex: '#22C55E',
    );

double _metres(LatLng a, LatLng b) {
  final mLng = 111320 * math.cos(a.latitude * math.pi / 180);
  final x = (a.longitude - b.longitude) * mLng;
  final y = (a.latitude - b.latitude) * 111320;
  return math.sqrt(x * x + y * y);
}

LatLng _centre(DemandHex h) => LatLng(
      h.corners.map((c) => c.latitude).reduce((a, b) => a + b) / 6,
      h.corners.map((c) => c.longitude).reduce((a, b) => a + b) / 6,
    );

void main() {
  // Real Winnipeg starter zones (driver_passenger_api demand_map_service).
  final downtown = _zone('Downtown', 49.8951, -97.1384, 1500, level: 'HIGH', m: 1.6);
  final exchange = _zone('Exchange District', 49.9008, -97.1342, 700, level: 'VERY_HIGH', m: 2.1);
  final airport = _zone('Airport', 49.9100, -97.2398, 1000, level: 'MEDIUM');
  final polo = _zone('Polo Park', 49.8854, -97.1939, 800);

  group('bolts: 1 quiet · 2 busy · 3 very busy', () {
    test('by demand', () {
      expect(DemandHeat.bolts(polo), 1);
      expect(DemandHeat.bolts(airport), 2);
      expect(DemandHeat.bolts(downtown), 3);
      expect(DemandHeat.bolts(exchange), 3);
    });

    test('Thrust raises them: 1.2× → 2, 1.5× → 3, never above 3', () {
      expect(DemandHeat.bolts(_zone('a', 0.1, 0.1, 500, m: 1.19)), 1);
      expect(DemandHeat.bolts(_zone('a', 0.1, 0.1, 500, m: 1.2)), 2);
      expect(DemandHeat.bolts(_zone('a', 0.1, 0.1, 500, m: 1.5)), 3);
      expect(DemandHeat.bolts(_zone('a', 0.1, 0.1, 500, level: 'VERY_HIGH', m: 3)), 3);
    });
  });

  test('the hottest colour is kept for very high demand or 2× Thrust', () {
    expect(DemandHeat.heat(exchange), 1.0);
    expect(DemandHeat.heat(downtown), lessThan(1.0));
    expect(DemandHeat.heat(polo), lessThan(DemandHeat.heat(airport)));
    expect(DemandHeat.colour(0), isNot(DemandHeat.colour(1)));
  });

  group('hexagon grid', () {
    test('covers each zone, hottest at the centre, fading to the edge', () {
      final tiles = DemandHexGrid.build([airport]);
      expect(tiles, isNotEmpty);
      final centre = LatLng(airport.centreLat, airport.centreLng);
      for (final t in tiles) {
        expect(_metres(_centre(t), centre), lessThan(airport.radiusM * 1.06));
        expect(t.corners, hasLength(6));
      }
      tiles.sort((a, b) =>
          _metres(_centre(a), centre).compareTo(_metres(_centre(b), centre)));
      expect(tiles.first.heat, greaterThan(tiles.last.heat));
      expect(tiles.last.heat, greaterThan(DemandHeat.heat(airport) * 0.45));
    });

    test('the same feed draws the same tiles (no shimmer between polls)', () {
      final a = DemandHexGrid.build([downtown, airport]).map((t) => t.key).toSet();
      final b = DemandHexGrid.build([downtown, airport]).map((t) => t.key).toSet();
      expect(a, b);
    });

    test('overlapping zones share tiles and the hotter one colours them', () {
      final both = DemandHexGrid.build([downtown, exchange]);
      final keys = both.map((t) => t.key).toList();
      expect(keys.toSet().length, keys.length, reason: 'one tile per spot');
      final core = both.reduce((a, b) => a.heat > b.heat ? a : b);
      expect(core.zone.zoneName, 'Exchange District');
    });

    test('a market with huge zones gets bigger tiles, not thousands of shapes', () {
      final big = [
        for (var i = 0; i < 6; i++) _zone('z$i', 49.8 + i * 0.1, -97.1, 6000),
      ];
      expect(DemandHexGrid.edgeFor(big), greaterThan(DemandHexGrid.edgeM));
      expect(DemandHexGrid.build(big).length, lessThan(DemandHexGrid.maxTiles * 1.3));
    });

    test('zones without a position are left out', () {
      expect(DemandHexGrid.build([_zone('nowhere', 0, 0, 800)]), isEmpty);
    });
  });

  test('one bolt badge per hotspot: a zone inside a bigger one shares it', () {
    final spots = DemandHexGrid.hotspots([downtown, exchange, airport, polo]);
    expect(spots.map((s) => s.zone.zoneName),
        unorderedEquals(['Downtown', 'Airport', 'Polo Park']));
    final dt = spots.firstWhere((s) => s.zone.zoneName == 'Downtown');
    expect(dt.hottest.zoneName, 'Exchange District');
    expect(dt.bolts, 3);
  });

  test('the badge grows with the bolts and has no text', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final one = await DemandBoltIcon.build(1, DemandHeat.colour(0.3), dark: false);
    final three = await DemandBoltIcon.build(3, DemandHeat.colour(1), dark: true);
    expect(three.width, greaterThan(one.width!));
    expect(one.height, three.height);
  });
}
