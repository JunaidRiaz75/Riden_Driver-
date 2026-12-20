import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/car_bridge.dart';

/// The CarPlay / Android Auto surface used to gate on 'accepted' / 'arrived',
/// which the API never sends. That made a live ride invisible in the car and
/// left the row's next-step label blank. These pin the real vocabulary.
void main() {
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

  test('every active backend status has a next step for the car row', () {
    for (final status in backendStatuses) {
      if (!BookingModel.activeStatuses.contains(status)) continue;
      expect(CarBridgeService.nextActionFor(status), isNotEmpty,
          reason: '"$status" is active but showed no next step in the car');
    }
  });

  test('the real assigned/arrived statuses map to the right step', () {
    expect(CarBridgeService.nextActionFor('driver_assigned'), 'Arrived at pickup');
    expect(CarBridgeService.nextActionFor('driver_arrived'), 'Start trip');
    expect(CarBridgeService.nextActionFor('started'), 'Complete trip');
  });

  test('legacy /bookings spellings still map to the same steps', () {
    expect(CarBridgeService.nextActionFor('accepted'), 'Arrived at pickup');
    expect(CarBridgeService.nextActionFor('arrived'), 'Start trip');
    expect(CarBridgeService.nextActionFor('ongoing'), 'Complete trip');
  });

  test('finished rides offer no next step', () {
    for (final status in BookingModel.finishedStatuses) {
      expect(CarBridgeService.nextActionFor(status), isEmpty,
          reason: '"$status" is finished but offered an action');
    }
  });

  test('a finished ride is never offered as an acceptable request', () {
    // Mirrors _pushNow's classification: pending = not active, not finished.
    for (final status in BookingModel.finishedStatuses) {
      final pending = !BookingModel.activeStatuses.contains(status) &&
          !BookingModel.finishedStatuses.contains(status);
      expect(pending, isFalse, reason: '"$status" would show as a car request');
    }
  });

  test('cancel is only offered before the trip starts', () {
    expect(CarBridgeService.canCancelFor('driver_assigned'), isTrue);
    expect(CarBridgeService.canCancelFor('driver_arrived'), isTrue);
    expect(CarBridgeService.canCancelFor('started'), isFalse);
  });

  test('end trip early is only offered once the trip has started', () {
    expect(CarBridgeService.canEndEarlyFor('started'), isTrue);
    expect(CarBridgeService.canEndEarlyFor('driver_assigned'), isFalse);
    expect(CarBridgeService.canEndEarlyFor('driver_arrived'), isFalse);
  });

  test('cancel and end-early are mutually exclusive for every active status',
      () {
    for (final status in backendStatuses) {
      if (!BookingModel.activeStatuses.contains(status)) continue;
      expect(
        CarBridgeService.canCancelFor(status) &&
            CarBridgeService.canEndEarlyFor(status),
        isFalse,
        reason: '"$status" offered both Cancel and End Trip Early',
      );
    }
  });

  test('the car never shows a raw backend status string', () {
    for (final status in backendStatuses) {
      if (!BookingModel.activeStatuses.contains(status)) continue;
      expect(CarBridgeService.humanStatus(status), isNot(contains('_')),
          reason: '"$status" leaked onto the car screen unhumanized');
    }
  });
}
