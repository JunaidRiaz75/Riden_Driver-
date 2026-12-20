import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/vehicle_profile.dart';

void main() {
  group('tryResolveVehicleColourName', () {
    test('tolerates a typo in a registry colour', () {
      expect(tryResolveVehicleColourName('Blac6'), 'black');
      expect(tryResolveVehicleColourName('whit'), 'white');
      expect(tryResolveVehicleColourName('silvr'), 'silver');
    });

    test('maps synonyms to the registry colour', () {
      expect(tryResolveVehicleColourName('Navy'), 'dark_blue');
      expect(tryResolveVehicleColourName('maroon'), 'burgundy');
      expect(tryResolveVehicleColourName('Charcoal'), 'grey');
    });

    test('finds the colour word inside a longer description', () {
      expect(tryResolveVehicleColourName('Metallic Gold'), 'gold');
      expect(tryResolveVehicleColourName('Dark Blue'), 'dark_blue');
    });

    test('is case- and hyphen-insensitive for exact registry names', () {
      expect(tryResolveVehicleColourName('BLACK'), 'black');
      expect(tryResolveVehicleColourName('dark-blue'), 'dark_blue');
    });

    test('returns null when nothing matches', () {
      expect(tryResolveVehicleColourName('Turquoise'), isNull);
    });

    test('returns null for empty, blank and null input', () {
      expect(tryResolveVehicleColourName(''), isNull);
      expect(tryResolveVehicleColourName('   '), isNull);
      expect(tryResolveVehicleColourName(null), isNull);
    });

    test('never throws on any text, including colours shorter than 4 letters',
        () {
      // "red" and "tan" are shorter than the 4-letter typo prefix.
      for (final text in ['Turquoise', 'x1y2z3', 'Sunset Orange?', 'zzzz']) {
        expect(() => tryResolveVehicleColourName(text), returnsNormally,
            reason: text);
      }
      expect(tryResolveVehicleColourName('Red'), 'red');
      expect(tryResolveVehicleColourName('Tan'), 'tan');
    });
  });

  group('resolveVehicleColourName', () {
    test('falls back to grey for unknown, empty or null', () {
      expect(resolveVehicleColourName('Turquoise'), 'grey');
      expect(resolveVehicleColourName(''), 'grey');
      expect(resolveVehicleColourName(null), 'grey');
    });

    test('agrees with tryResolveVehicleColourName when it matches', () {
      expect(resolveVehicleColourName('Blac6'), 'black');
      expect(resolveVehicleColourName('Navy'), 'dark_blue');
      expect(resolveVehicleColourName('Metallic Gold'), 'gold');
    });
  });
}
