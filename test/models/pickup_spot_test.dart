// Precise pickups: the rider's place name, street vs back lane, note and the
// "Booking for" driver note, from the ride_offer `pickup` object and from
// flat ride / booking JSON. Older servers send none of it.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/pickup_spot.dart';

void main() {
  final ride = <String, dynamic>{
    'id': '66f0c0ffee0000000000abcd',
    'status': 'requested',
    'pickup_lat': 49.8951,
    'pickup_lng': -97.1384,
    'pickup_address': '1485 Portage Ave, Winnipeg, MB',
    'dropoff_address': '2 Side St',
  };

  group('PickupSpot.fromRideJson', () {
    test('all fields, trimmed', () {
      final s = PickupSpot.fromRideJson({
        ...ride,
        'pickup_place_name': '  Polo Park – Door 3 ',
        'pickup_road': ' Portage Ave ',
        'pickup_kind': ' back_lane ',
        'pickup_note': '  By the blue bin  ',
        'driver_note': ' Booking for: Sam (+1 204 555 0100) ',
      });
      expect(s.placeName, 'Polo Park – Door 3');
      expect(s.road, 'Portage Ave');
      expect(s.kind, PickupKind.backLane);
      expect(s.isBackLane, isTrue);
      expect(s.note, 'By the blue bin');
      expect(s.driverNote, 'Booking for: Sam (+1 204 555 0100)');
      expect(s.hasPlace, isTrue);
      expect(s.hasAny, isTrue);
    });

    test('absent fields: nothing (older server)', () {
      final s = PickupSpot.fromRideJson(ride);
      expect(s.placeName, isNull);
      expect(s.road, isNull);
      expect(s.kind, isNull);
      expect(s.note, isNull);
      expect(s.driverNote, isNull);
      expect(s.hasAny, isFalse);
    });

    test('empty / whitespace / "null" / non-text become null', () {
      final s = PickupSpot.fromRideJson({
        'pickup_place_name': '   ',
        'pickup_road': '',
        'pickup_kind': null,
        'pickup_note': 'null',
        'driver_note': {'x': 1},
      });
      expect(s.hasAny, isFalse);
    });

    test('unknown kind is treated as absent; every known kind parses', () {
      expect(
        PickupSpot.fromRideJson({'pickup_kind': 'rooftop'}).kind,
        isNull,
      );
      expect(PickupSpot.fromRideJson({'pickup_kind': 'rooftop'}).hasAny,
          isFalse);
      for (final k in PickupKind.values) {
        expect(PickupSpot.fromRideJson({'pickup_kind': k.wire}).kind, k);
      }
      expect(PickupKind.parse('BACK_LANE'), PickupKind.backLane);
    });

    test('driver note alone: hasAny but no place', () {
      final s = PickupSpot.fromRideJson({'driver_note': 'Booking for: Sam'});
      expect(s.hasPlace, isFalse);
      expect(s.hasAny, isTrue);
    });
  });

  group('PickupSpot.fromOfferPickup', () {
    test('the offer pickup object, all fields', () {
      final s = PickupSpot.fromOfferPickup({
        'lat': 49.8951,
        'lng': -97.1384,
        'address': '1485 Portage Ave',
        'place_name': ' Polo Park ',
        'road': 'Portage Ave',
        'kind': 'street',
        'note': ' Blue jacket ',
      }, driverNote: 'Booking for: Sam');
      expect(s.placeName, 'Polo Park');
      expect(s.road, 'Portage Ave');
      expect(s.kind, PickupKind.street);
      expect(s.note, 'Blue jacket');
      expect(s.driverNote, 'Booking for: Sam');
    });

    test('today\'s pickup object {lat, lng, address}: nothing', () {
      final s = PickupSpot.fromOfferPickup({
        'lat': 49.8951,
        'lng': -97.1384,
        'address': '1485 Portage Ave',
      });
      expect(s.hasAny, isFalse);
    });

    test('absent / non-map pickup: nothing', () {
      expect(PickupSpot.fromOfferPickup(null).hasAny, isFalse);
      expect(PickupSpot.fromOfferPickup('1485 Portage Ave').hasAny, isFalse);
      expect(PickupSpot.fromOfferPickup('{not json').hasAny, isFalse);
      expect(PickupSpot.fromOfferPickup(42).hasAny, isFalse);
    });

    test('a push carries the object as a JSON string', () {
      final s = PickupSpot.fromOfferPickup(
        '{"place_name":"Main entrance","kind":"entrance","note":"  "}',
      );
      expect(s.placeName, 'Main entrance');
      expect(s.kind, PickupKind.entrance);
      expect(s.note, isNull);
    });

    test('unknown kind and whitespace-only fields are absent', () {
      final s = PickupSpot.fromOfferPickup({
        'kind': 'helipad',
        'place_name': ' ',
        'road': '\t',
      });
      expect(s.hasAny, isFalse);
    });
  });

  group('roadLine / fallback', () {
    test('road shown unless it only repeats "Back lane"', () {
      expect(const PickupSpot(road: 'Portage Ave').roadLine, 'Portage Ave');
      expect(
        const PickupSpot(road: 'Back lane', kind: PickupKind.backLane).roadLine,
        isNull,
      );
      expect(const PickupSpot(road: 'back lane').roadLine, isNull);
      expect(const PickupSpot().roadLine, isNull);
    });

    test('withFallback: place fields as a unit, driver note separately', () {
      const frame = PickupSpot(
        placeName: 'Polo Park',
        kind: PickupKind.backLane,
        note: 'Blue bin',
        driverNote: 'Booking for: Sam',
      );
      final fromRowWithNoteOnly = const PickupSpot(
        driverNote: 'Booking for: Alex',
      ).withFallback(frame);
      expect(fromRowWithNoteOnly.placeName, 'Polo Park');
      expect(fromRowWithNoteOnly.note, 'Blue bin');
      expect(fromRowWithNoteOnly.driverNote, 'Booking for: Alex');

      final rowWithPlace = const PickupSpot(
        placeName: 'Door 5',
      ).withFallback(frame);
      expect(rowWithPlace.placeName, 'Door 5');
      expect(rowWithPlace.note, isNull, reason: 'row is the whole place');
      expect(rowWithPlace.kind, isNull);
      expect(rowWithPlace.driverNote, 'Booking for: Sam');
    });
  });

  group('BookingModel', () {
    test('parses the flat pickup_* fields and driver_note', () {
      final b = BookingModel.fromJson({
        ...ride,
        'pickup_place_name': 'Polo Park – Door 3',
        'pickup_road': 'Portage Ave',
        'pickup_kind': 'street',
        'pickup_note': 'Blue jacket',
        'driver_note': 'Booking for: Sam (+1 204 555 0100)',
      });
      expect(b.pickupSpot.placeName, 'Polo Park – Door 3');
      expect(b.pickupSpot.road, 'Portage Ave');
      expect(b.pickupSpot.kind, PickupKind.street);
      expect(b.pickupSpot.note, 'Blue jacket');
      expect(b.pickupSpot.driverNote, 'Booking for: Sam (+1 204 555 0100)');
      // Nothing else moves: the point and the address are as before.
      expect(b.pickupLat, 49.8951);
      expect(b.pickupLng, -97.1384);
      expect(b.pickupAddress, '1485 Portage Ave, Winnipeg, MB');
      expect(b.pickupTitle, '1485 Portage Ave, Winnipeg, MB');
    });

    test('absent fields: PickupSpot.none, everything else as today', () {
      final b = BookingModel.fromJson(ride);
      expect(b.pickupSpot.hasAny, isFalse);
      expect(b.pickupTitle, '1485 Portage Ave, Winnipeg, MB');
    });

    test('keepPickupSpotFrom: same point only, never over newer data', () {
      final old = BookingModel.fromJson({
        ...ride,
        'pickup_place_name': 'Polo Park',
        'pickup_note': 'Blue jacket',
      });
      final bare = BookingModel.fromJson(ride)..keepPickupSpotFrom(old);
      expect(bare.pickupSpot.placeName, 'Polo Park');

      final moved = BookingModel.fromJson({...ride, 'pickup_lat': 49.9})
        ..keepPickupSpotFrom(old);
      expect(moved.pickupSpot.hasAny, isFalse);

      final newer = BookingModel.fromJson({
        ...ride,
        'pickup_place_name': 'Door 5',
      })..keepPickupSpotFrom(old);
      expect(newer.pickupSpot.placeName, 'Door 5');
      expect(newer.pickupSpot.note, isNull);
    });

    test('moving the pickup point drops the place, keeps the driver note',
        () {
      final b = BookingModel.fromJson({
        ...ride,
        'pickup_place_name': 'Polo Park',
        'pickup_kind': 'back_lane',
        'driver_note': 'Booking for: Sam',
      });
      b.updatePickupLocation(
        latitude: b.pickupLat,
        longitude: b.pickupLng,
        title: 't',
        address: 'a',
      );
      expect(b.pickupSpot.placeName, 'Polo Park', reason: 'same point');
      b.updatePickupLocation(
        latitude: 49.9,
        longitude: -97.2,
        title: 't',
        address: 'a',
      );
      expect(b.pickupSpot.hasPlace, isFalse);
      expect(b.pickupSpot.driverNote, 'Booking for: Sam');
    });
  });

  group('offer frame', () {
    setUp(() => Get.testMode = true);

    test('the ride_offer pickup fills an /available row that lacks it', () {
      final c = BookingController();
      c.recordOfferStops({
        'event': 'ride_offer',
        'ride_id': '66f0c0ffee0000000000abcd',
        'pickup': {
          'lat': 49.8951,
          'lng': -97.1384,
          'address': '1485 Portage Ave',
          'place_name': 'Polo Park',
          'road': 'Back lane',
          'kind': 'back_lane',
          'note': 'Gate code 1234',
        },
        'driver_note': 'Booking for: Sam',
      });
      final b = c.withOfferFrame(BookingModel.fromJson(ride));
      expect(b.pickupSpot.placeName, 'Polo Park');
      expect(b.pickupSpot.isBackLane, isTrue);
      expect(b.pickupSpot.roadLine, isNull);
      expect(b.pickupSpot.note, 'Gate code 1234');
      expect(b.pickupSpot.driverNote, 'Booking for: Sam');

      // The row's own fields win over the frame's.
      final row = c.withOfferFrame(
        BookingModel.fromJson({...ride, 'pickup_place_name': 'Door 5'}),
      );
      expect(row.pickupSpot.placeName, 'Door 5');
    });

    test('a frame without the new fields changes nothing', () {
      final c = BookingController();
      c.recordOfferStops({
        'event': 'ride_offer',
        'ride_id': '66f0c0ffee0000000000abcd',
        'pickup': {'lat': 49.8951, 'lng': -97.1384, 'address': 'x'},
      });
      final b = c.withOfferFrame(BookingModel.fromJson(ride));
      expect(b.pickupSpot.hasAny, isFalse);
    });
  });
}
