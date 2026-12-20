import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';

BookingModel rideWith(String status) =>
    BookingModel.fromJson(<String, dynamic>{'id': 1, 'status': status});

void main() {
  // The backend's RideStatus enum, verified against the API's /openapi.json.
  const backendStatuses = <String>[
    'requested',
    'driver_assigned',
    'driver_arrived',
    'started',
    'completed',
    'cancelled',
    'ended_early',
    'expired',
  ];

  test('every backend status is classified exactly once', () {
    for (final status in backendStatuses) {
      final r = rideWith(status);
      final buckets = [r.isActiveRide, r.isFinished, r.isOpenRequest]
          .where((b) => b)
          .length;
      expect(buckets, 1, reason: '"$status" landed in $buckets buckets');
    }
  });

  test('a ride the driver is on counts as active', () {
    // These are what the API actually sends; the app used to gate on
    // 'accepted'/'ongoing'/'active', which it never sends.
    expect(rideWith('driver_assigned').isActiveRide, isTrue);
    expect(rideWith('driver_arrived').isActiveRide, isTrue);
    expect(rideWith('started').isActiveRide, isTrue);
  });

  test('legacy statuses still count as active', () {
    // The older /bookings endpoints do emit these.
    expect(rideWith('accepted').isActiveRide, isTrue);
    expect(rideWith('ongoing').isActiveRide, isTrue);
    expect(rideWith('active').isActiveRide, isTrue);
  });

  test('an unaccepted offer is an open request, not an active ride', () {
    expect(rideWith('requested').isOpenRequest, isTrue);
    expect(rideWith('requested').isActiveRide, isFalse);
  });

  test('an accepted ride is NOT treated as an open request', () {
    // The regression that broke the cancellation watcher: driver_assigned
    // failed every '!= accepted && != ongoing && != active' check, so the app
    // treated a ride it was actively driving as an unaccepted offer.
    for (final status in ['driver_assigned', 'driver_arrived', 'started']) {
      expect(rideWith(status).isOpenRequest, isFalse, reason: status);
    }
  });

  test('terminal statuses are finished and never active', () {
    for (final status in ['completed', 'cancelled', 'ended_early', 'expired']) {
      expect(rideWith(status).isFinished, isTrue, reason: status);
      expect(rideWith(status).isActiveRide, isFalse, reason: status);
      expect(rideWith(status).isOpenRequest, isFalse, reason: status);
    }
  });

  test('cancellation is detected', () {
    expect(rideWith('cancelled').isCancelled, isTrue);
    expect(rideWith('started').isCancelled, isFalse);
    expect(rideWith('expired').isCancelled, isFalse);
  });

  test('an unknown status degrades to an open request, not an active ride', () {
    // Safer default: a ride we cannot classify must never be treated as one
    // the driver is already committed to.
    final r = rideWith('some_future_status');
    expect(r.isActiveRide, isFalse);
    expect(r.isOpenRequest, isTrue);
  });
}
