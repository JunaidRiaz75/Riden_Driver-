import 'package:riden_driver_app/utils/market_currency.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/activity_dropoff_override_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

BookingModel rideWith(String status, [Map<String, dynamic> extra = const {}]) =>
    BookingModel.fromJson(<String, dynamic>{
      'id': 1,
      'status': status,
      ...extra,
    });

void main() {
  group('live ride payload', () {
    test('live pickup and drop-off locations can be replaced locally', () {
      final booking = rideWith('started', {
        'pickup_lat': 31.5,
        'pickup_lng': 74.3,
        'dropoff_lat': 31.6,
        'dropoff_lng': 74.4,
      });

      booking.updatePickupLocation(
        latitude: 31.51,
        longitude: 74.31,
        title: 'Actual pickup',
        address: '1 Pickup Street',
      );
      booking.updateDestinationLocation(
        latitude: 31.61,
        longitude: 74.41,
        title: 'Actual drop-off',
        address: '2 Drop-off Street',
      );

      expect((booking.pickupLat, booking.pickupLng), (31.51, 74.31));
      expect(booking.pickupTitle, 'Actual pickup');
      expect(booking.pickupAddress, '1 Pickup Street');
      expect((booking.dropoffLat, booking.dropoffLng), (31.61, 74.41));
      expect(booking.destinationTitle, 'Actual drop-off');
      expect(booking.destinationAddress, '2 Drop-off Street');
    });

    test(
      'unwraps response envelopes and keeps sibling passenger and ETA data',
      () {
        final live = BookingModel.normalizeLiveRidePayload({
          'data': {
            'live': {
              'ride': {
                'id': 'r1',
                'status': 'started',
                'pickup_lat': 31.5,
                'pickup_lng': 74.3,
                'dropoff_lat': 31.6,
                'dropoff_lng': 74.4,
                'dropoff_address': 'Updated destination',
                'estimated_fare': 13.61,
                'stops': [
                  {
                    'lat': 31.55,
                    'lng': 74.35,
                    'address': 'Added stop',
                    'status': 'pending',
                  },
                ],
              },
              'passenger': {'name': 'Rider'},
              'eta': {'minutes': 9},
            },
          },
        });
        final booking = BookingModel.fromJson(live);

        expect(booking.dropoffLat, 31.6);
        expect(booking.dropoffLng, 74.4);
        expect(booking.destinationAddress, 'Updated destination');
        expect(booking.stops, hasLength(1));
        expect(booking.stops.single.address, 'Added stop');
        expect(live['passenger'], {'name': 'Rider'});
        expect(live['eta'], {'minutes': 9});
      },
    );

    test('reads passenger live coordinates separately from pickup', () {
      final booking = BookingModel.fromJson({
        'id': 'r1',
        'status': 'driver_assigned',
        'pickup_lat': 31.5,
        'pickup_lng': 74.3,
        'passenger': {
          'current_location': {'latitude': '31.51', 'longitude': '74.31'},
        },
      });

      expect(booking.passengerCurrentLat, 31.51);
      expect(booking.passengerCurrentLng, 74.31);
      expect(booking.pickupLat, 31.5);
      expect(booking.pickupLng, 74.3);
    });

    test('reads GeoJSON passenger coordinates and rejects invalid values', () {
      expect(
        BookingModel.passengerCurrentCoordinates({
          'passenger_live_location': {
            'type': 'Point',
            'coordinates': [74.31, 31.51],
          },
        }),
        (31.51, 74.31),
      );
      expect(
        BookingModel.passengerCurrentCoordinates({
          'passenger_current_location': {'lat': 91, 'lng': 181},
        }),
        isNull,
      );
    });

    test(
      'keeps sibling live passenger coordinates when unwrapping snapshots',
      () {
        final live = BookingModel.normalizeLiveRidePayload({
          'data': {
            'ride': {'id': 'r1', 'status': 'driver_assigned'},
            'passenger_current_location': {'lat': 31.51, 'lng': 74.31},
          },
        });
        final booking = BookingModel.fromJson(live);

        expect(booking.passengerCurrentLat, 31.51);
        expect(booking.passengerCurrentLng, 74.31);
      },
    );
  });

  group('Activities actual drop-off override', () {
    test(
      'restores the saved actual drop-off over stale history coordinates',
      () async {
        SharedPreferences.setMockInitialValues({});
        final completedRide = rideWith('ended_early', {
          'id': 'ride-early-1',
          'dropoff_lat': 31.6,
          'dropoff_lng': 74.4,
        });
        completedRide.updateDestinationLocation(
          latitude: 31.62,
          longitude: 74.42,
          title: 'Drop-off location',
          address: 'Actual drop-off address',
        );

        await ActivityDropoffOverrideStore.save(completedRide);

        final historyRide = rideWith('ended_early', {
          'id': 'ride-early-1',
          'dropoff_lat': 31.6,
          'dropoff_lng': 74.4,
          'dropoff_address': 'Original destination',
        });
        await ActivityDropoffOverrideStore.applyTo(historyRide);

        expect(
          (historyRide.dropoffLat, historyRide.dropoffLng),
          (31.62, 74.42),
        );
        expect(historyRide.destinationTitle, 'Drop-off location');
        expect(historyRide.destinationAddress, 'Actual drop-off address');
      },
    );

    test('does not apply a saved drop-off to a different ride', () async {
      SharedPreferences.setMockInitialValues({});
      final completedRide = rideWith('ended_early', {
        'id': 'ride-early-1',
        'dropoff_lat': 31.62,
        'dropoff_lng': 74.42,
      });
      await ActivityDropoffOverrideStore.save(completedRide);

      final otherRide = rideWith('completed', {
        'id': 'ride-early-2',
        'dropoff_lat': 31.6,
        'dropoff_lng': 74.4,
      });
      await ActivityDropoffOverrideStore.applyTo(otherRide);

      expect((otherRide.dropoffLat, otherRide.dropoffLng), (31.6, 74.4));
    });

    test(
      'restores actual pickup and drop-off even when both are the same place',
      () async {
        SharedPreferences.setMockInitialValues({});
        final completedRide = rideWith('completed', {
          'id': 'same-place-ride',
          'pickup_lat': 31.52,
          'pickup_lng': 74.35,
          'dropoff_lat': 31.6,
          'dropoff_lng': 74.4,
        });
        completedRide.updatePickupLocation(
          latitude: 31.521,
          longitude: 74.351,
          title: 'Actual pickup',
          address: 'Pickup GPS address',
        );
        completedRide.updateDestinationLocation(
          latitude: 31.521,
          longitude: 74.351,
          title: 'Actual drop-off',
          address: 'Drop-off GPS address',
        );

        await ActivityDropoffOverrideStore.save(completedRide);

        final historyRide = rideWith('completed', {
          'id': 'same-place-ride',
          'pickup_lat': 31.52,
          'pickup_lng': 74.35,
          'dropoff_lat': 31.6,
          'dropoff_lng': 74.4,
        });
        await ActivityDropoffOverrideStore.applyTo(historyRide);

        expect(
          (historyRide.pickupLat, historyRide.pickupLng),
          (31.521, 74.351),
        );
        expect(historyRide.pickupAddress, 'Pickup GPS address');
        expect(
          (historyRide.dropoffLat, historyRide.dropoffLng),
          (31.521, 74.351),
        );
        expect(historyRide.destinationAddress, 'Drop-off GPS address');
      },
    );
  });

  group('activity buckets', () {
    test('completed and ended_early count as completed trips', () {
      for (final s in ['completed', 'ended_early']) {
        final r = rideWith(s);
        expect(r.isCompletedTrip, isTrue, reason: s);
        expect(r.isCancelledTrip, isFalse, reason: s);
      }
    });

    test(
      'cancelled, no_show, expired and rejected count as cancelled trips',
      () {
        for (final s in ['cancelled', 'no_show', 'expired', 'rejected']) {
          final r = rideWith(s);
          expect(r.isCancelledTrip, isTrue, reason: s);
          expect(r.isCompletedTrip, isFalse, reason: s);
        }
      },
    );

    test('a ride in progress is neither completed nor cancelled', () {
      for (final s in [
        'requested',
        'driver_assigned',
        'driver_arrived',
        'started',
      ]) {
        final r = rideWith(s);
        expect(r.isCompletedTrip, isFalse, reason: s);
        expect(r.isCancelledTrip, isFalse, reason: s);
      }
    });
  });

  group('driverAmountLabel', () {
    test('uses the driver earning when present', () {
      final r = rideWith('completed', {
        'currency': 'CAD',
        'driver_earning': 12.4,
        'final_fare': 20,
      });
      expect(r.driverAmountLabel, 'C\$12.40');
      expect(r.driverAmountLabel, isNot(contains('20.00')));
      expect(r.driverAmountCaption, 'You made');
    });

    test('a settled ride with a tip shows earning + tip, with a breakdown', () {
      final r = rideWith('completed', {
        'currency': 'CAD',
        'driver_earning': 12.4,
        'tip': 2,
      });
      expect(r.driverAmountLabel, 'C\$14.40');
      expect(r.tipLabel, 'C\$2.00');
      expect(r.earningBreakdown, 'Earnings C\$12.40 + tip C\$2.00');
    });

    test('the legacy tip_amount counts as the tip', () {
      final r = rideWith('completed', {
        'currency': 'CAD',
        'driver_earning': 10,
        'tip_amount': 1.5,
      });
      expect(r.driverAmountLabel, 'C\$11.50');
    });

    test('a zero tip adds nothing and shows no breakdown', () {
      final r = rideWith('completed', {
        'currency': 'CAD',
        'driver_earning': 10,
        'tip': 0,
      });
      expect(r.driverAmountLabel, 'C\$10.00');
      expect(r.tipLabel, isNull);
      expect(r.earningBreakdown, isNull);
    });

    test('a zero earning is still shown as an amount, not a dash', () {
      final r = rideWith('completed', {'currency': 'CAD', 'driver_earning': 0});
      expect(r.driverAmountLabel, 'C\$0.00');
    });

    test('a cancelled ride without earnings shows a dash', () {
      final r = rideWith('cancelled', {'currency': 'CAD', 'final_fare': 20});
      expect(r.earningLabel, isNull);
      expect(r.driverAmountLabel, '—');
    });

    test('no_show and expired rides without earnings also show a dash', () {
      for (final s in ['no_show', 'expired', 'rejected']) {
        expect(
          rideWith(s, {'estimated_fare': 20}).driverAmountLabel,
          '—',
          reason: s,
        );
      }
    });

    test('a cancelled ride that still paid the driver shows the earning', () {
      final r = rideWith('cancelled', {
        'currency': 'CAD',
        'driver_earning': 5,
        'final_fare': 20,
      });
      expect(r.driverAmountLabel, 'C\$5.00');
    });

    test('a live ride shows the net estimate, never the rider fare', () {
      final r = rideWith('started', {
        'currency': 'CAD',
        'estimated_fare': 18.5,
        'driver_earning_estimate': 13.2,
      });
      expect(r.earningLabel, isNull);
      expect(r.driverAmountLabel, 'C\$13.20');
      expect(r.driverAmountCaption, 'Est. earnings');
    });

    test('a live ride without an estimate shows a dash (old server)', () {
      final r = rideWith('requested', {
        'currency': 'CAD',
        'estimated_fare': 18.5,
      });
      expect(r.driverAmountLabel, '—');
    });

    test('a completed ride whose earning is not settled shows a dash', () {
      final r = rideWith('completed', {'currency': 'CAD', 'final_fare': 20});
      expect(r.driverAmountLabel, '—');
    });
  });

  group('tripDurationLabel / tripDistanceLabel', () {
    test('use the measured values when present', () {
      final r = rideWith('completed', {
        'actual_duration_min': 24.4,
        'actual_distance_km': 7.26,
        'estimated_duration_min': 18,
        'estimated_distance_km': 5.0,
      });
      expect(r.tripDurationLabel, '24 mins');
      expect(r.tripDistanceLabel, '7.3 km');
    });

    test('measured durations over an hour are shown in hours', () {
      final r = rideWith('completed', {'actual_duration_min': 75});
      expect(r.tripDurationLabel, '1 hr 15 mins');
    });

    test('fall back to the estimates otherwise', () {
      final r = rideWith('cancelled', {
        'estimated_duration_min': 18,
        'estimated_distance_km': 5.0,
      });
      expect(r.tripDurationLabel, '18 mins');
      expect(r.tripDistanceLabel, '5.0 km');
      expect(r.tripDurationLabel, r.destinationTime);
      expect(r.tripDistanceLabel, r.destinationDistance);
    });

    test('a measured zero is used, not replaced by the estimate', () {
      final r = rideWith('ended_early', {
        'actual_duration_min': 0,
        'actual_distance_km': 0,
        'estimated_duration_min': 18,
        'estimated_distance_km': 5.0,
      });
      expect(r.tripDurationLabel, '1 min');
      expect(r.tripDistanceLabel, '0.0 km');
    });
  });

  group('earningLabel currency', () {
    test('CAD uses C\$ with no space', () {
      final r = rideWith('completed', {
        'currency': 'CAD',
        'driver_earning': 12.4,
      });
      expect(r.earningLabel, 'C\$12.40');
    });

    test('PKR uses "Rs " with a space', () {
      final r = rideWith('completed', {
        'currency': 'PKR',
        'driver_earning': 1240,
      });
      expect(r.earningLabel, 'Rs 1240.00');
    });

    test('the earning uses the ride currency symbol', () {
      final payloads = <Map<String, dynamic>>[
        {'currency': 'CAD'},
        {'currency': 'PKR'},
        {'currency': 'USD'},
        {'currency': 'GBP'},
        {'currency': 'INR'},
        {'currency_symbol': 'Rs'},
        {'currency_symbol': '\$ '},
        // No currency: inferred from the pickup coordinates.
        {'pickup_lat': 31.5204, 'pickup_lng': 74.3587}, // Lahore
        {'pickup_lat': 49.2827, 'pickup_lng': -123.1207}, // Vancouver
        {'pickup_lat': 49.8951, 'pickup_lng': -97.1384}, // Winnipeg
      ];
      for (final p in payloads) {
        final r = rideWith('completed', {...p, 'driver_earning': 12.4});
        expect(r.earningLabel, '${r.currencySymbol}12.40', reason: '$p');
        expect(r.currencySymbol, isNotEmpty, reason: '$p');
      }
    });

    test('a coordinate-inferred PKR ride is labelled in rupees', () {
      final r = rideWith('completed', {
        'pickup_lat': 31.5204,
        'pickup_lng': 74.3587,
        'driver_earning': 800,
      });
      expect(r.earningLabel, 'Rs 800.00');
    });

    test('no currency in the payload: the driver market currency', () {
      MarketCurrency.setForTest('CAD');
      addTearDown(() => MarketCurrency.setForTest(null));
      expect(
        rideWith('completed', {'driver_earning': 9.5}).earningLabel,
        'C\$9.50',
      );
      MarketCurrency.setForTest('PKR');
      expect(
        rideWith('completed', {'driver_earning': 9.5}).earningLabel,
        'Rs 9.50',
      );
    });

    test('no currency, no market, no coordinates: never assumes CAD', () {
      MarketCurrency.setForTest(null);
      final r = rideWith('completed', {'driver_earning': 9.5});
      expect(r.earningLabel, isNot(startsWith('C\$')));
    });

    test('is null while the backend has not computed the earning', () {
      expect(rideWith('completed', {'currency': 'CAD'}).earningLabel, isNull);
    });
  });
}
