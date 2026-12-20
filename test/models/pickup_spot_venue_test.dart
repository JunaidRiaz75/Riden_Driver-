// Pickup spots at airports and busy places: the venue's name, the spot's
// name / level / instructions and kind "spot", from the ride_offer `pickup`
// object and from flat ride JSON. Older servers send none of it.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/pickup_spot.dart';

void main() {
  final ride = <String, dynamic>{
    'id': '66f0c0ffee0000000000abcd',
    'status': 'requested',
    'pickup_lat': 49.9045,
    'pickup_lng': -97.2269,
    'pickup_address': '2000 Wellington Ave, Winnipeg, MB',
    'dropoff_address': '2 Side St',
  };

  final spotRide = <String, dynamic>{
    ...ride,
    'pickup_place_name': 'YWG Airport',
    'pickup_road': 'Rideshare zone',
    'pickup_kind': 'spot',
    'pickup_venue_name': ' YWG Airport ',
    'pickup_spot_name': ' Rideshare zone ',
    'pickup_spot_level': ' Level 2 ',
    'pickup_spot_instructions': ' Follow the green signs to the parkade. ',
  };

  group('PickupSpot.fromRideJson (venue spot)', () {
    test('all spot fields, trimmed, kind spot', () {
      final s = PickupSpot.fromRideJson(spotRide);
      expect(s.venueName, 'YWG Airport');
      expect(s.spotName, 'Rideshare zone');
      expect(s.spotLevel, 'Level 2');
      expect(s.spotInstructions, 'Follow the green signs to the parkade.');
      expect(s.kind, PickupKind.spot);
      expect(s.isSpot, isTrue);
      expect(s.isBackLane, isFalse);
      expect(s.title, 'YWG Airport');
      expect(s.spotLine, 'Rideshare zone · Level 2');
      expect(s.roadLine, isNull, reason: 'road only repeats the spot name');
      expect(s.hasPlace, isTrue);
    });

    test('absent spot fields: Part 1 behaviour unchanged', () {
      final s = PickupSpot.fromRideJson({
        ...ride,
        'pickup_place_name': 'Polo Park',
        'pickup_road': 'Portage Ave',
        'pickup_kind': 'street',
      });
      expect(s.venueName, isNull);
      expect(s.spotName, isNull);
      expect(s.spotLevel, isNull);
      expect(s.spotInstructions, isNull);
      expect(s.isSpot, isFalse);
      expect(s.title, 'Polo Park');
      expect(s.spotLine, isNull);
      expect(s.roadLine, 'Portage Ave');
      expect(PickupSpot.fromRideJson(ride).hasAny, isFalse);
    });

    test('a spot field alone counts as place; blanks are absent', () {
      expect(
        PickupSpot.fromRideJson({
          'pickup_spot_instructions': 'Door 5',
        }).hasPlace,
        isTrue,
      );
      final blank = PickupSpot.fromRideJson({
        'pickup_venue_name': ' ',
        'pickup_spot_name': '',
        'pickup_spot_level': 'null',
        'pickup_spot_instructions': {'x': 1},
      });
      expect(blank.hasAny, isFalse);
      expect(blank.isSpot, isFalse);
    });

    test('spot line: name or level alone; kind "spot" parses', () {
      expect(const PickupSpot(spotName: 'Door 5').spotLine, 'Door 5');
      expect(const PickupSpot(spotLevel: 'Level 1').spotLine, 'Level 1');
      expect(PickupKind.parse('SPOT'), PickupKind.spot);
      expect(const PickupSpot(kind: PickupKind.spot).isSpot, isTrue);
      expect(const PickupSpot(spotName: 'Door 5').isSpot, isTrue);
    });

    test('title falls back to the place name without a venue', () {
      expect(
        const PickupSpot(placeName: 'Door 5', spotName: 'Door 5').title,
        'Door 5',
      );
      expect(const PickupSpot().title, isNull);
    });
  });

  group('PickupSpot.fromOfferPickup (venue spot)', () {
    test('the offer pickup object with the spot fields', () {
      final s = PickupSpot.fromOfferPickup({
        'lat': 49.9045,
        'lng': -97.2269,
        'address': '2000 Wellington Ave',
        'place_name': 'YWG Airport',
        'road': 'Rideshare zone',
        'kind': 'spot',
        'note': 'Blue suitcase',
        'venue_name': 'YWG Airport',
        'spot_name': 'Rideshare zone',
        'spot_level': 'Level 2',
        'spot_instructions': 'Parkade, Level 2, by the elevators.',
      }, driverNote: 'Booking for: Sam');
      expect(s.venueName, 'YWG Airport');
      expect(s.spotName, 'Rideshare zone');
      expect(s.spotLevel, 'Level 2');
      expect(s.spotInstructions, 'Parkade, Level 2, by the elevators.');
      expect(s.kind, PickupKind.spot);
      expect(s.note, 'Blue suitcase');
      expect(s.driverNote, 'Booking for: Sam');
    });

    test('a push carries the object as a JSON string', () {
      final s = PickupSpot.fromOfferPickup(
        '{"venue_name":"YWG Airport","spot_name":"Door 5","kind":"spot"}',
      );
      expect(s.venueName, 'YWG Airport');
      expect(s.spotName, 'Door 5');
      expect(s.spotLevel, isNull);
      expect(s.isSpot, isTrue);
    });

    test('without the spot fields: as Part 1', () {
      final s = PickupSpot.fromOfferPickup({
        'place_name': 'Polo Park',
        'kind': 'back_lane',
      });
      expect(s.isSpot, isFalse);
      expect(s.isBackLane, isTrue);
      expect(s.venueName, isNull);
    });
  });

  group('carry-over', () {
    test('withFallback carries the spot fields with the place', () {
      const frame = PickupSpot(
        placeName: 'YWG Airport',
        kind: PickupKind.spot,
        venueName: 'YWG Airport',
        spotName: 'Rideshare zone',
        spotLevel: 'Level 2',
        spotInstructions: 'Parkade',
      );
      final s = const PickupSpot(
        driverNote: 'Booking for: Alex',
      ).withFallback(frame);
      expect(s.venueName, 'YWG Airport');
      expect(s.spotName, 'Rideshare zone');
      expect(s.spotLevel, 'Level 2');
      expect(s.spotInstructions, 'Parkade');
      expect(s.driverNote, 'Booking for: Alex');

      // A row with its own place is the whole truth: no frame spot.
      final row = const PickupSpot(placeName: 'Door 5').withFallback(frame);
      expect(row.venueName, isNull);
      expect(row.spotName, isNull);
      expect(row.isSpot, isFalse);
    });

    test('BookingModel parses the flat spot fields', () {
      final b = BookingModel.fromJson(spotRide);
      expect(b.pickupSpot.venueName, 'YWG Airport');
      expect(b.pickupSpot.spotLine, 'Rideshare zone · Level 2');
      expect(b.pickupLat, 49.9045);
      expect(b.pickupAddress, '2000 Wellington Ave, Winnipeg, MB');
    });

    test('keepPickupSpotFrom keeps the spot for the same point only', () {
      final old = BookingModel.fromJson(spotRide);
      final bare = BookingModel.fromJson(ride)..keepPickupSpotFrom(old);
      expect(bare.pickupSpot.spotName, 'Rideshare zone');
      expect(
        bare.pickupSpot.spotInstructions,
        'Follow the green signs to the parkade.',
      );

      final moved = BookingModel.fromJson({...ride, 'pickup_lat': 49.9})
        ..keepPickupSpotFrom(old);
      expect(moved.pickupSpot.hasAny, isFalse);
    });

    test('moving the pickup point drops the spot, keeps the driver note', () {
      final b = BookingModel.fromJson({
        ...spotRide,
        'driver_note': 'Booking for: Sam',
      });
      b.updatePickupLocation(
        latitude: 49.95,
        longitude: -97.2,
        title: 't',
        address: 'a',
      );
      expect(b.pickupSpot.isSpot, isFalse);
      expect(b.pickupSpot.venueName, isNull);
      expect(b.pickupSpot.spotInstructions, isNull);
      expect(b.pickupSpot.driverNote, 'Booking for: Sam');
    });

    group('offer frame', () {
      setUp(() => Get.testMode = true);

      test('the ride_offer spot fills an /available row that lacks it', () {
        final c = BookingController();
        c.recordOfferStops({
          'event': 'ride_offer',
          'ride_id': '66f0c0ffee0000000000abcd',
          'pickup': {
            'lat': 49.9045,
            'lng': -97.2269,
            'address': '2000 Wellington Ave',
            'place_name': 'YWG Airport',
            'road': 'Rideshare zone',
            'kind': 'spot',
            'venue_name': 'YWG Airport',
            'spot_name': 'Rideshare zone',
            'spot_level': 'Level 2',
            'spot_instructions': 'Parkade',
          },
        });
        final b = c.withOfferFrame(BookingModel.fromJson(ride));
        expect(b.pickupSpot.isSpot, isTrue);
        expect(b.pickupSpot.title, 'YWG Airport');
        expect(b.pickupSpot.spotLine, 'Rideshare zone · Level 2');
        expect(b.pickupSpot.spotInstructions, 'Parkade');
      });
    });
  });
}
