// P7 repro: display rounding — banner distance and Thrust labels.
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/demand_zone.dart';
import 'package:riden_driver_app/services/nav_guidance.dart';

DemandZone zone(double surge) => DemandZone.fromJson(
    <String, dynamic>{'zone_name': 'Z', 'surge_multiplier': surge});

void main() {
  test('975-999 m in the turn banner reads as 1.0 km, not "1000 m"', () {
    expect(NavGuidance.shortDistance(990), '1.0 km');
    expect(NavGuidance.spokenDistance(990), '1.0 kilometers');
  });

  test('a 1.25x Thrust zone is not advertised as 1.3x', () {
    expect(zone(1.25).surgeLabel, isNot('1.3× Thrust'));
  });

  test('rounding edges: metres, km, 10 km', () {
    expect(NavGuidance.shortDistance(970), '950 m');
    expect(NavGuidance.shortDistance(975), '1.0 km');
    expect(NavGuidance.shortDistance(1240), '1.2 km');
    expect(NavGuidance.shortDistance(9960), '10 km');
    expect(NavGuidance.spokenDistance(9960), '10 kilometers');
    expect(NavGuidance.shortDistance(96), '100 m');
  });

  test('Thrust multiplier: up to 2 decimals, no trailing zeros', () {
    expect(zone(1.25).surgeLabel, '1.25× Thrust');
    expect(zone(1.5).surgeLabel, '1.5× Thrust');
    expect(zone(2.0).surgeLabel, '2× Thrust');
    expect(DemandZone.formatMultiplier(1.10), '1.1');
    expect(DemandZone.formatMultiplier(1.333), '1.33');
  });
}
