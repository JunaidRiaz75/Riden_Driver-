// `driver_offer` (DriverRideOfferInfo) on /driver-rides/available items: the
// offer card shows trip distance/time and the driver's estimated earning,
// never an invented fare.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/driver_offer.dart';

/// Shaped like a live `RideResponse` from GET /driver-rides/available.
Map<String, dynamic> _ride([Map<String, dynamic> extra = const {}]) => {
  'id': '66f0c0ffee0000000000abcd',
  'status': 'requested',
  'currency': 'CAD',
  'estimated_fare': 24.5,
  'estimated_distance_km': 12.3,
  'estimated_duration_min': 18,
  'pickup_lat': 49.28,
  'pickup_lng': -123.12,
  'vehicle_id': null,
  ...extra,
};

const _offer = {
  'driver_to_pickup_distance_km': 1.84,
  'driver_to_pickup_duration_min': 4.3,
  'pickup_to_destination_distance_km': 12.3,
  'pickup_to_destination_duration_min': 18.0,
  'total_distance_km': 14.14,
  'total_duration_min': 22.3,
  'driver_location_available': true,
  'driver_to_pickup_route_source': 'google',
  'estimated_driver_earning': 18.62,
  'currency': 'CAD',
};

void main() {
  group('DriverOfferInfo.fromJson', () {
    test('reads every field of the schema', () {
      final o = DriverOfferInfo.fromJson(_offer)!;
      expect(o.driverToPickupDistanceKm, 1.84);
      expect(o.driverToPickupDurationMin, 4.3);
      expect(o.pickupToDestinationDistanceKm, 12.3);
      expect(o.pickupToDestinationDurationMin, 18.0);
      expect(o.totalDistanceKm, 14.14);
      expect(o.totalDurationMin, 22.3);
      expect(o.driverLocationAvailable, isTrue);
      expect(o.estimatedDriverEarning, 18.62);
      expect(o.currency, 'CAD');
      expect(o.hasPickupLeg, isTrue);
    });

    test('no driver GPS: the pickup leg and earning stay null', () {
      final o = DriverOfferInfo.fromJson({
        'driver_to_pickup_distance_km': null,
        'driver_to_pickup_duration_min': null,
        'pickup_to_destination_distance_km': 12.3,
        'pickup_to_destination_duration_min': 18,
        'total_distance_km': null,
        'total_duration_min': null,
        'driver_location_available': false,
      })!;
      expect(o.hasPickupLeg, isFalse);
      expect(o.estimatedDriverEarning, isNull);
      expect(o.currency, isNull);
      expect(o.pickupToDestinationDurationMin, 18.0);
    });

    test('absent or not a map: null', () {
      expect(DriverOfferInfo.fromJson(null), isNull);
      expect(DriverOfferInfo.fromJson('x'), isNull);
    });
  });

  group('offer card numbers', () {
    test('pickup fields stay available but the offer lines show the trip', () {
      final b = BookingModel.fromJson(_ride({'driver_offer': _offer}));
      expect(b.pickupDistance, '1.8 km');
      expect(b.pickupEtaLabel, '4 mins');
      expect(b.offerDistanceLine, '12.3 km trip');
      expect(b.offerTimeLine, '18 mins trip');
    });

    test(
      'without driver_offer the pickup distance is unknown, not the trip',
      () {
        final b = BookingModel.fromJson(_ride());
        expect(b.pickupDistance, isEmpty);
        expect(b.pickupEtaLabel, isEmpty);
        // The card falls back to the trip, and says it is the trip.
        expect(b.offerDistanceLine, '12.3 km trip');
        expect(b.offerTimeLine, '18 mins trip');
      },
    );

    test('driver_offer without the pickup leg also falls back to the trip', () {
      final b = BookingModel.fromJson(
        _ride({
          'driver_offer': {
            'pickup_to_destination_distance_km': 12.3,
            'pickup_to_destination_duration_min': 18,
            'driver_location_available': false,
          },
        }),
      );
      expect(b.pickupDistance, isEmpty);
      expect(b.offerDistanceLine, '12.3 km trip');
    });

    test("the driver's estimated earning is shown when sent", () {
      final b = BookingModel.fromJson(_ride({'driver_offer': _offer}));
      expect(b.estimateLabel, r'C$18.62');
      expect(b.offerAmountLabel, r'C$18.62');
      expect(b.offerAmountCaption, 'Your est. earning');
    });

    test('driver_earning_estimate on the ride is read first', () {
      final b = BookingModel.fromJson(
        _ride({'driver_earning_estimate': 19.1, 'driver_offer': _offer}),
      );
      expect(b.offerAmountLabel, r'C$19.10');
    });

    test('no earning: a dash, never the rider fare (Amendment 3)', () {
      final b = BookingModel.fromJson(
        _ride({
          'driver_offer': {..._offer, 'estimated_driver_earning': null},
        }),
      );
      expect(b.estimateLabel, isNull);
      expect(b.offerAmountLabel, '—');
      expect(b.offerAmountLabel, isNot(contains('24.50')));
      expect(b.offerAmountCaption, 'Earnings shown after trip');
    });

    // The row GET /driver-rides/available returns today for a booked
    // Vancouver ride (backend tests/test_offer_earning_vancouver.py): the
    // passenger fare is gone (Amendment 3), the net estimate is on the ride
    // and under driver_offer. Builds before 2026-10-08 read the fare here
    // and fell back to a literal "C$0.00".
    Map<String, dynamic> backendRow({double? estimate}) => {
      'id': '6acd4ead062097e321f2cd7a',
      'status': 'requested',
      'driver_earning_estimate': estimate,
      'driver_earning': null,
      'tip': null,
      'currency': 'CAD',
      'pickup_lat': 49.2827,
      'pickup_lng': -123.1207,
      'dropoff_lat': 49.2606,
      'dropoff_lng': -123.246,
      'estimated_distance_km': 5.0,
      'estimated_duration_min': 10.0,
      'driver_offer': {
        'driver_to_pickup_distance_km': 0.0,
        'driver_to_pickup_duration_min': 1.0,
        'pickup_to_destination_distance_km': 5.0,
        'pickup_to_destination_duration_min': 10.0,
        'driver_location_available': true,
        'estimated_driver_earning': estimate,
        'currency': 'CAD',
        'requested_product_name': 'Standard Car',
        'requested_category': 'standard',
        'is_class_upgrade': false,
      },
      'vehicle_category': 'standard',
    };

    test('the real /available row shows the net estimate in CAD', () {
      final b = BookingModel.fromJson(backendRow(estimate: 9.77));
      expect(b.offerAmountLabel, r'C$9.77');
      expect(b.offerAmountCaption, 'Your est. earning');
    });

    test('a row with no estimate and no fare never shows C\$0.00', () {
      final b = BookingModel.fromJson(backendRow());
      expect(b.offerAmountLabel, '—');
      expect(b.offerAmountLabel, isNot(contains('0.00')));
      expect(b.offerAmountCaption, 'Earnings shown after trip');
      expect(b.activeEarningLabel, '—');
      expect(b.driverAmountLabel, '—');
    });

    test('a ride_offer push estimate string is read as a number', () {
      final b = BookingModel.fromJson({
        ...backendRow(),
        'driver_earning_estimate': '9.77',
      });
      expect(b.offerAmountLabel, r'C$9.77');
    });

    test('no amount at all: a dash, not one made up from the distance', () {
      final b = BookingModel.fromJson({
        'id': 'r1',
        'status': 'requested',
        'estimated_distance': 10,
      });
      expect(b.offerAmountLabel, '—');
    });
  });

  group('vehicle_id', () {
    test('an ObjectId is kept as a string', () {
      final b = BookingModel.fromJson(
        _ride({'vehicle_id': '66f0c0ffee0000000000beef'}),
      );
      expect(b.vehicleId, '66f0c0ffee0000000000beef');
    });

    test('absent or null: null', () {
      expect(BookingModel.fromJson(_ride()).vehicleId, isNull);
      expect(BookingModel.fromJson({'id': 'r1'}).vehicleId, isNull);
    });

    test('legacy vehicle_id_candidate still read', () {
      expect(
        BookingModel.fromJson({
          'id': 'r1',
          'vehicle_id_candidate': 7,
        }).vehicleId,
        '7',
      );
    });
  });
}
