import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/driver_vehicle.dart';

/// The garage model behind Vehicle Settings: parsing GET /driver/vehicle/all
/// and GET /driver/vehicle, prefilling the edit form, and building the
/// PUT /driver/vehicle/{id} body from only what the driver changed.
void main() {
  // GET /driver/vehicle (VehicleResponse): the full record.
  final full = DriverVehicle.fromJson({
    'id': 'v1',
    'model': 'Toyota Camry',
    'plate_number': 'ABC-123',
    'color': 'Silver',
    'category': 'economy',
    'vehicle_type': 'sedan',
    'manufacturing_year': 2019,
    'seating_capacity': 4,
    'photo_url': null,
    'is_active': true,
    'verification_status': 'approved',
  });

  group('DriverVehicle.fromJson', () {
    test('reads the full record, year and seats included', () {
      expect(full.id, 'v1');
      expect(full.model, 'Toyota Camry');
      expect(full.plate, 'ABC-123');
      expect(full.vehicleType, 'sedan');
      expect(full.manufacturingYear, 2019);
      expect(full.seatingCapacity, 4);
      expect(full.isActive, isTrue);
      expect(full.isApproved, isTrue);
      expect(full.verificationLabel, isEmpty);
    });

    test('a garage item has no year/seats/type: they stay null, not guessed', () {
      final list = DriverVehicle.listFromGarage({
        'items': [
          {
            'id': 'v1',
            'model': 'Toyota Camry',
            'plate_number': 'ABC-123',
            'color': 'Silver',
            'category': 'economy',
            'is_primary': true,
            'is_active': true,
            'verification_status': 'approved',
            'next_inspection_due_at': null,
          },
          {
            'id': 'v2',
            'model': 'Honda CR-V',
            'plate_number': 'XYZ-9',
            'color': 'Blue',
            'category': 'suv',
            'is_primary': false,
            'is_active': false,
            'verification_status': 'pending',
          },
          {'model': 'no id — dropped'},
        ],
      });
      expect(list.map((v) => v.id), ['v1', 'v2']);
      expect(list[0].isPrimary, isTrue);
      final second = list[1];
      expect(second.manufacturingYear, isNull);
      expect(second.seatingCapacity, isNull);
      expect(second.vehicleType, isNull);
      expect(second.isApproved, isFalse);
      expect(second.verificationLabel, 'Awaiting approval');
    });

    test('an unexpected garage body is an empty list', () {
      expect(DriverVehicle.listFromGarage(null), isEmpty);
      expect(DriverVehicle.listFromGarage({'detail': 'x'}), isEmpty);
    });
  });

  group('prefill (bodyTypeFor / wheelchairFor / powertrainFor)', () {
    test('an older record prefills from vehicle_type and its class', () {
      expect(bodyTypeFor(full), 'sedan');
      expect(wheelchairFor(full), isFalse);
      expect(powertrainFor(full), isNull);
      expect(bodyTypeFor(DriverVehicle.fromJson({'id': 'x', 'vehicle_type': 'minibus'})), 'van');
      expect(bodyTypeFor(DriverVehicle.fromJson({'id': 'x'})), isNull);
      expect(wheelchairFor(DriverVehicle.fromJson({'id': 'x'})), isNull);
      expect(wheelchairFor(DriverVehicle.fromJson({'id': 'x', 'category': 'handicap'})), isTrue);
    });

    test('a newer record prefills from its own facts', () {
      final v = DriverVehicle.fromJson({
        'id': 'n1',
        'vehicle_type': 'van',
        'body_type': 'minivan',
        'wheelchair_accessible': false,
        'powertrain': 'electric',
      });
      expect(bodyTypeFor(v), 'minivan');
      expect(wheelchairFor(v), isFalse);
      expect(powertrainFor(v), 'electric');
      expect(v.isElectric, isTrue);
      expect(v.factsSupported, isTrue);
    });
  });

  group('vehicleEditChanges', () {
    Map<String, dynamic> unchanged(DriverVehicle v) => vehicleEditChanges(
          v,
          model: v.model,
          plate: v.plate,
          color: v.color,
          bodyType: bodyTypeFor(v),
          wheelchairAccessible: wheelchairFor(v),
          powertrain: powertrainFor(v),
          seatingCapacity: v.seatingCapacity,
          manufacturingYear: v.manufacturingYear,
        );

    test('saving the prefilled form untouched sends nothing', () {
      expect(unchanged(full), isEmpty);
    });

    test('a colour fix sends only the colour — never a derived category', () {
      final premium = DriverVehicle.fromJson({
        'id': 'v9',
        'model': 'BMW 5',
        'plate_number': 'LUX-1',
        'color': 'Black',
        'category': 'premium',
        'vehicle_type': 'sedan',
        'manufacturing_year': 2022,
        'seating_capacity': 4,
        'verification_status': 'approved',
      });
      final changes = vehicleEditChanges(
        premium,
        model: 'BMW 5',
        plate: 'LUX-1',
        color: 'Midnight Black',
        bodyType: 'sedan',
        wheelchairAccessible: false,
        seatingCapacity: 4,
        manufacturingYear: 2022,
      );
      expect(changes, {'color': 'Midnight Black'});
    });

    test('changed plate, year and seats are sent as typed', () {
      final changes = vehicleEditChanges(
        full,
        model: ' Toyota Camry ',
        plate: 'NEW-777 ',
        color: 'Silver',
        bodyType: 'sedan',
        seatingCapacity: 5,
        manufacturingYear: 2021,
      );
      expect(changes, {
        'plate_number': 'NEW-777',
        'seating_capacity': 5,
        'manufacturing_year': 2021,
      });
    });

    test('older server: a new body type also sends the category the tag rules imply', () {
      final changes = vehicleEditChanges(
        full,
        model: full.model,
        plate: full.plate,
        color: full.color,
        bodyType: 'suv',
      );
      // SUV files as suv on the older server, which differs from the
      // stored class, so the category travels with it.
      expect(changes,
          {'body_type': 'suv', 'vehicle_type': 'suv', 'category': 'suv'});
    });

    test('older server: turning on wheelchair access files the car as handicap', () {
      final changes = vehicleEditChanges(
        full,
        model: full.model,
        plate: full.plate,
        color: full.color,
        wheelchairAccessible: true,
      );
      expect(changes, {'wheelchair_accessible': true, 'category': 'handicap'});
    });

    test('newer server: facts only, never a category', () {
      final v = DriverVehicle.fromJson({
        'id': 'n2',
        'model': 'Toyota Sienna',
        'plate_number': 'S-1',
        'color': 'White',
        'category': 'standard',
        'vehicle_type': 'van',
        'body_type': 'minivan',
        'seating_capacity': 5,
        'wheelchair_accessible': false,
        'powertrain': 'gas',
      });
      final changes = vehicleEditChanges(
        v,
        model: v.model,
        plate: v.plate,
        color: v.color,
        bodyType: 'minivan',
        wheelchairAccessible: true,
        powertrain: 'hybrid',
        seatingCapacity: 7,
      );
      expect(changes, {
        'wheelchair_accessible': true,
        'powertrain': 'hybrid',
        'seating_capacity': 7,
      });
    });

    test('a changed model also sends the known make', () {
      final changes = vehicleEditChanges(full,
          model: 'Honda Accord', plate: full.plate, color: full.color);
      expect(changes, {'model': 'Honda Accord', 'make': 'Honda'});
    });

    test('fields the form left unset are never sent (garage item edit)', () {
      final item = DriverVehicle.fromJson({
        'id': 'v2',
        'model': 'Honda CR-V',
        'plate_number': 'XYZ-9',
        'color': 'Blue',
        'category': 'suv',
      });
      final changes = vehicleEditChanges(
        item,
        model: 'Honda CR-V',
        plate: 'XYZ-9',
        color: 'Blue',
      );
      expect(changes, isEmpty);
    });

    test('canonicalVehicleCategory folds the legacy aliases', () {
      expect(canonicalVehicleCategory('economy'), 'standard');
      expect(canonicalVehicleCategory('Luxury'), 'premium');
      expect(canonicalVehicleCategory('handicap'), 'handicap');
      expect(canonicalVehicleCategory('suv'), 'suv');
    });
  });

  group('saved vehicle: tag, review, age', () {
    test('shows the assigned tag and "Under review by Riden"', () {
      final n = savedVehicleNotice(DriverVehicle.fromJson({
        'id': 'w1',
        'body_tag': 'wheelchair',
        'body_tag_display': 'Wheelchair accessible',
        'body_tag_review': 'pending',
        'age_eligible': true,
        'age_block': null,
      }));
      expect(n.message, 'Tag: Wheelchair accessible\nUnder review by Riden');
      expect(n.warn, isFalse);
    });

    test('a too-old car shows the server message verbatim', () {
      const msg = 'This vehicle is older than Vancouver allows (max 10 years).';
      final v = DriverVehicle.fromJson({
        'id': 'o1',
        'body_tag': 'standard',
        'age_eligible': false,
        'age_block': {'code': 'VEHICLE_TOO_OLD', 'message': msg},
      });
      expect(v.ageBlockMessage, msg);
      final n = savedVehicleNotice(v);
      expect(n.warn, isTrue);
      expect(n.message, 'Tag: Standard\n$msg');
    });

    test('a refused make-primary for age uses the server words', () {
      const body =
          '{"detail":{"code":"VEHICLE_TOO_OLD","message":"Too old for Winnipeg."}}';
      final e = makePrimaryError(409, body);
      expect(e.title, 'Vehicle too old');
      expect(e.message, 'Too old for Winnipeg.');
      expect(vehicleEditErrorTitle(409, body), 'Vehicle too old');
    });
  });

  group('the class lock (409 VEHICLE_CATEGORY_LOCKED)', () {
    const locked =
        '{"detail":{"code":"VEHICLE_CATEGORY_LOCKED","message":"Your vehicle class is set by Riden. Contact support to change it."}}';

    test("shows the server's polite message under its own title", () {
      expect(vehicleApiMessage(locked, 'f'),
          'Your vehicle class is set by Riden. Contact support to change it.');
      expect(vehicleEditErrorTitle(409, locked), 'Tag set by Riden');
    });

    test('other 409s are still the duplicate plate', () {
      expect(vehicleEditErrorTitle(409, '{"detail":"Vehicle plate already exists"}'),
          'Plate already registered');
      expect(vehicleEditErrorTitle(400, locked), 'Could not save');
    });
  });

  group('vehicleApiMessage', () {
    test('surfaces the server detail', () {
      expect(
        vehicleApiMessage(
            '{"detail":"This vehicle must pass verification before it can be your active vehicle."}',
            'fallback'),
        'This vehicle must pass verification before it can be your active vehicle.',
      );
      expect(vehicleApiMessage('{"detail":{"message":"nope"}}', 'f'), 'nope');
    });

    test('a 422 list gives its first message without the pydantic prefix', () {
      expect(
        vehicleApiMessage(
            '{"detail":[{"loc":["body","manufacturing_year"],"msg":"Value error, Manufacturing year is invalid."}]}',
            'f'),
        'Manufacturing year is invalid.',
      );
    });

    test('unreadable bodies fall back', () {
      expect(vehicleApiMessage('<html>', 'fallback'), 'fallback');
      expect(vehicleApiMessage('[]', 'fallback'), 'fallback');
    });
  });
}
