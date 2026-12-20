import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/ride_ending.dart';

void main() {
  test('passenger cancelling before the ride starts is detected', () {
    final e = RideEnding.detect({'status': 'cancelled'});
    expect(e, isNotNull);
    expect(e!.title, 'Ride Cancelled');
    expect(e.message, contains('cancelled'));
  });

  test('passenger ending an in-progress ride early is detected', () {
    // The regression: /rides/{id}/end-early sets 'ended_early', NOT
    // 'cancelled', so the old `status == "cancelled"` check saw nothing.
    final e = RideEnding.detect({
      'status': 'ended_early',
      'ended_early': true,
      'early_end_role': 'passenger',
    });
    expect(e, isNotNull);
    expect(e!.title, 'Ride Ended');
    expect(e.message, contains('ended this ride early'));
  });

  test("the passenger's reason is surfaced when given", () {
    final e = RideEnding.detect({
      'status': 'ended_early',
      'early_end_role': 'passenger',
      'early_end_reason': 'Changed my mind',
    });
    expect(e!.message, contains('Changed my mind'));
  });

  test('the driver ending their own ride is NOT reported to them', () {
    final e = RideEnding.detect({
      'status': 'ended_early',
      'ended_early': true,
      'early_end_role': 'driver',
    });
    expect(e, isNull);
  });

  test('ended_early flag alone is enough, even without the status', () {
    // Defensive: the flag and the status are set independently by the API.
    final e = RideEnding.detect({'status': 'started', 'ended_early': true});
    expect(e, isNotNull);
  });

  test('a live ride is not an ending', () {
    for (final status in ['requested', 'driver_assigned', 'driver_arrived', 'started']) {
      expect(RideEnding.detect({'status': status}), isNull, reason: status);
    }
  });

  test('a normally completed ride is not an ending', () {
    // Completion is the happy path — it must not fire a cancellation alert.
    expect(RideEnding.detect({'status': 'completed'}), isNull);
  });

  test('an expired request is not reported as a cancellation', () {
    // Nobody cancelled it; saying so would be a lie to the driver.
    expect(RideEnding.detect({'status': 'expired'}), isNull);
  });

  test('missing and malformed fields are handled', () {
    expect(RideEnding.detect({}), isNull);
    expect(RideEnding.detect({'status': null}), isNull);
    expect(
      RideEnding.detect({'status': 'ended_early', 'early_end_role': null}),
      isNotNull,
      reason: 'unknown role should still alert; only an explicit driver role suppresses',
    );
  });

  group('cancelled_by / no_show (RideResponse and the ride_cancelled frame)', () {
    test('passenger', () {
      final e = RideEnding.detect({'status': 'cancelled', 'cancelled_by': 'passenger'});
      expect(e!.message, 'The passenger cancelled this ride.');
    });

    test('system is Riden, stale says why', () {
      expect(
        RideEnding.detect({'status': 'cancelled', 'cancelled_by': 'system'})!.message,
        'Ride cancelled by Riden.',
      );
      expect(
        RideEnding.fromCancelledFrame(
                {'cancelled_by': 'system', 'reason': 'stale', 'no_show': false})
            .message,
        'Ride cancelled by Riden: it was no longer active.',
      );
    });

    test('no-show wins over cancelled_by', () {
      for (final e in [
        RideEnding.detect(
            {'status': 'cancelled', 'cancelled_by': 'system', 'no_show': true}),
        RideEnding.fromCancelledFrame(
            {'cancelled_by': 'system', 'no_show': true, 'reason': 'no_show'}),
        RideEnding.fromCancelledFrame({'cancelled_by': 'system', 'no_show': 'true'}),
        RideEnding.detect({'status': 'no_show'}),
      ]) {
        expect(e!.title, 'Marked as no-show');
      }
    });

    test('the driver is never told the passenger cancelled their own cancel', () {
      expect(
        RideEnding.detect({'status': 'cancelled', 'cancelled_by': 'driver'})!.message,
        'You cancelled this ride.',
      );
    });

    test('an older API without the fields reads as before', () {
      expect(RideEnding.detect({'status': 'cancelled'}),
          same(RideEnding.passengerCancelled));
      expect(RideEnding.fromCancelledFrame({}), same(RideEnding.passengerCancelled));
    });
  });

  group('staff actions from the console (cancelled_by "admin")', () {
    test('a staff cancel is support, never the passenger', () {
      expect(
        RideEnding.fromCancelledFrame(
            {'cancelled_by': 'admin', 'reason': 'admin', 'no_show': false}),
        same(RideEnding.cancelledBySupport),
      );
      final e =
          RideEnding.detect({'status': 'cancelled', 'cancelled_by': 'admin'});
      expect(e, same(RideEnding.cancelledBySupport));
      expect(e!.message, 'Riden support cancelled this ride.');
    });

    test('a reassign says the trip went to another driver', () {
      final frame = RideEnding.fromCancelledFrame(
          {'cancelled_by': 'admin', 'reason': 'reassigned'});
      expect(frame, same(RideEnding.reassignedBySupport));
      expect(frame.message,
          "Support reassigned this trip to another driver. You're free to take new rides.");
      // The poll: the ride doc's reason, under either key.
      for (final key in ['cancellation_reason', 'reason']) {
        expect(
          RideEnding.detect(
              {'status': 'cancelled', 'cancelled_by': 'admin', key: 'Reassigned'}),
          same(RideEnding.reassignedBySupport),
          reason: key,
        );
      }
    });

    test('a doc reason other than "reassigned" changes no wording', () {
      expect(
        RideEnding.detect({
          'status': 'cancelled',
          'cancelled_by': 'passenger',
          'cancellation_reason': 'no_show',
        }),
        same(RideEnding.passengerCancelled),
      );
      expect(
        RideEnding.detect({
          'status': 'cancelled',
          'cancelled_by': 'admin',
          'cancellation_reason': 'Driver asked us to',
        }),
        same(RideEnding.cancelledBySupport),
      );
    });

    test('no-show still wins over a staff cancel', () {
      expect(
        RideEnding.fromCancelledFrame(
            {'cancelled_by': 'admin', 'no_show': true, 'reason': 'reassigned'}),
        same(RideEnding.noShow),
      );
    });
  });
}
