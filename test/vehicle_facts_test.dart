import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/vehicle_facts.dart';

/// Drivers give facts only; these are the request fields and the fallback
/// category an older server (that still requires one) is sent.
void main() {
  test('the form offers the seven body types and four powertrains', () {
    expect(kVehicleBodyTypes.keys,
        ['compact', 'hatchback', 'sedan', 'suv', 'minivan', 'van', 'pickup']);
    expect(kVehiclePowertrains.keys, ['gas', 'hybrid', 'plug_in_hybrid', 'electric']);
  });

  test('facts serialise with the legacy vehicle_type, never a category', () {
    const f = VehicleFacts(
        bodyType: 'minivan', seats: 7, wheelchairAccessible: false, powertrain: 'electric');
    expect(f.toJson(), {
      'body_type': 'minivan',
      'vehicle_type': 'van',
      'seating_capacity': 7,
      'wheelchair_accessible': false,
      'powertrain': 'electric',
    });
    expect(legacyVehicleTypeFor('compact'), 'sedan');
  });

  test('older-server category follows the tag rules', () {
    expect(legacyCategoryFor('sedan', 4, true), 'handicap');
    expect(legacyCategoryFor('minivan', 7, true), 'handicap');
    expect(legacyCategoryFor('minivan', 6, false), 'van');
    expect(legacyCategoryFor('van', 8, false), 'van');
    expect(legacyCategoryFor('minivan', 5, false), 'standard');
    expect(legacyCategoryFor('compact', 4, false), 'economy');
    expect(legacyCategoryFor('hatchback', 4, false), 'economy');
    expect(legacyCategoryFor('sedan', 4, false), 'standard');
    expect(legacyCategoryFor('suv', 5, false), 'suv');
    expect(legacyCategoryFor('pickup', 4, false), 'standard');
  });

  test('a 422 naming category means an older server', () {
    expect(
        serverWantsCategory(422,
            '{"detail":[{"type":"missing","loc":["body","category"],"msg":"Field required"}]}'),
        isTrue);
    expect(
        serverWantsCategory(422,
            '{"detail":[{"loc":["body","manufacturing_year"],"msg":"Value error, too old"}]}'),
        isFalse);
    expect(serverWantsCategory(409, '"category"'), isFalse);
  });

  test('make is read off a known "Make Model"', () {
    expect(makeFromModelText('Toyota Camry'), 'Toyota');
    expect(makeFromModelText('Zoomcar X'), '');
  });
}
