// QA 2026-12-16 live sim (L-1): after the app was reopened straight into a
// live ride, the 8 s position heartbeat never started again. The server
// kept the pre-ride position and, 15 min after the trip, its stale sweep took
// the driver offline while the app still said "You're Online".

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/home/home.dart';

void main() {
  test('reopened into a pickup or a trip while online: heartbeat runs', () {
    expect(heartbeatOnRideResume(DriverState.arriving, true), isTrue);
    expect(heartbeatOnRideResume(DriverState.activeRide, true), isTrue);
  });

  test('offline, or not reopened into a ride: left to the other paths', () {
    expect(heartbeatOnRideResume(DriverState.arriving, false), isFalse);
    expect(heartbeatOnRideResume(DriverState.activeRide, false), isFalse);
    // online/moving restores go through _resumeDutySession instead.
    expect(heartbeatOnRideResume(DriverState.online, true), isFalse);
    expect(heartbeatOnRideResume(null, true), isFalse);
  });
}
