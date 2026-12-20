// P6-02: the server lets a driver report an issue on a CANCELLED ride they
// were assigned to, for 24 h (trip_issue_service._window_open). The app's
// TripIssueWindow says closed, so TripIssueEntry hides "Report an issue".
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/trip_issue.dart';

void main() {
  test('cancelled-after-assignment ride (e.g. a no-show) is reportable', () {
    final now = DateTime.utc(2026, 10, 10, 12);
    final ride = BookingModel.fromJson({
      'id': '66f0c0ffee0000000000abcd',
      'status': 'cancelled',
      'cancelled_by': 'system',
      'no_show': true,
      'driver_id': 'd1',
      'pickup_address': '1 Main St',
      'dropoff_address': '2 Side St',
    });
    expect(TripIssueWindow.isOpen(ride, now: now), isTrue,
        reason: 'server _window_open: CANCELLED + driver_assigned_at within 24 h');
  });

  test('cancelled ride: open for 24 h from cancelled_at / updated_at', () {
    final now = DateTime.utc(2026, 10, 10, 12);
    BookingModel r(Map<String, dynamic> extra) => BookingModel.fromJson({
          'id': 'r', 'status': 'cancelled',
          'pickup_address': 'a', 'dropoff_address': 'b', ...extra,
        });
    expect(TripIssueWindow.isOpen(r({'cancelled_at': '2026-10-09T13:00:00Z'}), now: now), isTrue);
    expect(TripIssueWindow.isOpen(r({'cancelled_at': '2026-10-09T11:00:00Z'}), now: now), isFalse);
    expect(TripIssueWindow.isOpen(r({'updated_at': '2026-10-09T13:00:00Z'}), now: now), isTrue);
    expect(TripIssueWindow.isOpen(r({'updated_at': '2026-10-09T11:00:00Z'}), now: now), isFalse);
    expect(TripIssueWindow.isOpen(r({'status': 'expired'}), now: now), isFalse);
  });
}
