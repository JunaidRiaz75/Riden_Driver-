// CarPlay live map (2026-11-27): the car shows Apple's map with pins at all
// times — the driver ("You") plus the pickup until the trip starts, then the
// drop-off — and the phone re-sends the driver's position only when the car
// map would show the move.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/car_bridge.dart';

import 'support/fare_scan.dart';

BookingModel _ride(String status) => BookingModel.fromJson(hostileRide({
      'status': status,
      'pickup_lat': 49.2827,
      'pickup_lng': -123.1207,
      'dropoff_lat': 49.2606,
      'dropoff_lng': -123.2460,
      'driver_offer': {
        'driver_to_pickup_distance_km': 1.8,
        'driver_to_pickup_duration_min': 4,
        'estimated_driver_earning': 18.62,
        'currency': 'CAD',
      },
    }));

Map<String, dynamic> _state(String status, {double? lat, double? lng}) =>
    CarBridgeService.carState(
      online: true,
      booking: status.isEmpty ? null : _ride(status),
      status: status,
      driverLat: lat,
      driverLng: lng,
    );

void main() {
  test('idle: only the driver pin, once the phone has a fix', () {
    final s = _state('', lat: 49.054, lng: -122.784);
    expect(s['driverLat'], 49.054);
    expect(s['driverLng'], -122.784);
    expect(s['targetLabel'], '');
    expect(_state('')['driverLat'], 0.0, reason: 'no fix yet → no pin');
  });

  test('offer and to-pickup show the pickup; the trip shows the drop-off', () {
    for (final st in ['requested', 'driver_assigned', 'driver_arrived']) {
      final s = _state(st, lat: 49.05, lng: -122.78);
      expect(s['targetLabel'], 'Pickup', reason: st);
      expect(s['targetLat'], 49.2827);
      expect(s['targetLng'], -123.1207);
    }
    final trip = _state('started', lat: 49.05, lng: -122.78);
    expect(trip['targetLabel'], 'Drop-off');
    expect(trip['targetLat'], 49.2606);
  });

  test('a request also pins the drop-off with the trip length; a live ride does not', () {
    final offer = _state('requested', lat: 49.05, lng: -122.78);
    expect(offer['dropLat'], 49.2606);
    expect(offer['dropLng'], -123.2460);
    expect(offer['dropAddress'], '2 Side St');
    expect(offer['tripLine'], startsWith('12.3 km'));
    expect(offer['tripLine'], endsWith(' trip'));
    final toPickup = _state('driver_assigned', lat: 49.05, lng: -122.78);
    expect(toPickup['dropLat'], 0.0);
    expect(toPickup['dropAddress'], '');
    expect(toPickup['tripLine'], '');
  });

  test('a ride without coordinates has no target pin', () {
    final b = BookingModel.fromJson(hostileRide({'status': 'driver_assigned'}));
    final pins = CarBridgeService.mapPinsFor(b, CarPhase.toPickup, driverLat: 1, driverLng: 2);
    expect(pins['targetLabel'], '');
    expect(pins['targetLat'], 0.0);
  });

  test('moves are pushed when the car map would show them, not every GPS tick', () {
    bool push(double dLat, Duration since, {bool first = false}) =>
        CarBridgeService.locationWorthPushing(
          last: first ? null : (49.0, -122.0),
          now: (49.0 + dLat, -122.0),
          sinceLast: since,
        );
    expect(push(0, Duration.zero, first: true), isTrue);
    expect(push(0.001, const Duration(seconds: 1)), isFalse, reason: 'within 3 s');
    expect(push(0.0003, const Duration(seconds: 5)), isTrue, reason: '~33 m');
    expect(push(0.0001, const Duration(seconds: 5)), isFalse, reason: '~11 m, fresh');
    expect(push(0.0001, const Duration(seconds: 20)), isTrue, reason: 'stale + moved');
    expect(push(0, const Duration(seconds: 60)), isFalse, reason: 'parked');
  });
}
