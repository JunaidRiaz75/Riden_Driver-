// A ride booked ahead carries `scheduled_at` (UTC ISO-8601) on the offer,
// the /available row, the accept response and the live ride. Null, missing or
// garbage = an on-demand ride, which must look exactly as before.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/scheduled_pickup.dart';
import 'package:riden_driver_app/services/car_bridge.dart';

void main() {
  final base = <String, dynamic>{
    'id': '66f0c0ffee0000000000abcd',
    'status': 'requested',
    'currency': 'CAD',
    'pickup_address': '1 Main St',
    'dropoff_address': '2 Side St',
  };

  group('parse', () {
    test('a zoned ISO string', () {
      expect(
        ScheduledPickup.parse('2026-11-08T23:40:00Z'),
        DateTime.utc(2026, 11, 8, 23, 40),
      );
      expect(
        ScheduledPickup.parse('2026-11-08T23:40:00+00:00'),
        DateTime.utc(2026, 11, 8, 23, 40),
      );
      expect(
        ScheduledPickup.parse('2026-11-08T15:40:00-08:00'),
        DateTime.utc(2026, 11, 8, 23, 40),
      );
    });

    test('a Python isoformat without a zone is UTC', () {
      expect(
        ScheduledPickup.parse('2026-11-08T23:40:00.123456'),
        DateTime.utc(2026, 11, 8, 23, 40, 0, 123, 456),
      );
    });

    test('null, missing, blank, "null" and garbage are on-demand', () {
      for (final v in [null, '', '   ', 'null', 'soon', 42, true, <int>[]]) {
        expect(ScheduledPickup.parse(v), isNull, reason: '$v');
      }
    });
  });

  group('BookingModel.fromJson', () {
    test('present', () {
      final b = BookingModel.fromJson({
        ...base,
        'scheduled_at': '2026-11-08T23:40:00Z',
      });
      expect(b.isScheduled, isTrue);
      expect(b.scheduledAt, DateTime.utc(2026, 11, 8, 23, 40));
      expect(b.scheduledOfferBadge, startsWith('Scheduled · Pickup '));
      expect(b.scheduledPickupLine, startsWith('Scheduled pickup '));
    });

    test('null or missing', () {
      for (final b in [
        BookingModel.fromJson(base),
        BookingModel.fromJson({...base, 'scheduled_at': null}),
      ]) {
        expect(b.isScheduled, isFalse);
        expect(b.scheduledAt, isNull);
        expect(b.scheduledOfferBadge, isNull);
        expect(b.scheduledPickupLine, isNull);
      }
    });

    test('a bad string', () {
      final b = BookingModel.fromJson({...base, 'scheduled_at': 'tomorrow'});
      expect(b.isScheduled, isFalse);
      expect(b.scheduledOfferBadge, isNull);
    });
  });

  group('time label (local time)', () {
    // Built in local time, so the expectations hold in any test time zone.
    final now = DateTime(2026, 11, 8, 15, 10);

    test('today: the clock only', () {
      final at = DateTime(2026, 11, 8, 15, 40).toUtc();
      expect(ScheduledPickup.time(at, now: now), '3:40 PM');
      expect(
        ScheduledPickup.offerBadge(at, now: now),
        'Scheduled · Pickup 3:40 PM',
      );
      expect(
        ScheduledPickup.sheetLine(at, now: now),
        'Scheduled pickup 3:40 PM',
      );
    });

    test('another day this week: the weekday too', () {
      // 2026-11-08 is a Sunday; the 14th a Saturday.
      final at = DateTime(2026, 11, 14, 15, 40).toUtc();
      expect(ScheduledPickup.time(at, now: now), 'Sat 3:40 PM');
      final tomorrow = DateTime(2026, 11, 9, 0, 15).toUtc();
      expect(ScheduledPickup.time(tomorrow, now: now), 'Mon 12:15 AM');
    });

    test('a week or more away: the date', () {
      final at = DateTime(2026, 11, 20, 9, 5).toUtc();
      expect(ScheduledPickup.time(at, now: now), 'Nov 20 9:05 AM');
    });
  });

  group('car screens', () {
    Map<String, dynamic> state(String status, Map<String, dynamic> extra) =>
        CarBridgeService.carState(
          online: true,
          booking: BookingModel.fromJson({...base, 'status': status, ...extra}),
          status: status,
        );

    test('on-demand: unchanged text', () {
      expect(
        state('requested', const {})['requestSubtitle'],
        '1 Main St → 2 Side St',
      );
      expect(
        state('driver_assigned', const {})['activeSubtitle'],
        isNot(contains('Scheduled')),
      );
    });

    test('scheduled: offer and pickup legs say so, the trip does not', () {
      const at = {'scheduled_at': '2026-11-08T23:40:00Z'};
      expect(
        state('requested', at)['requestSubtitle'],
        allOf(startsWith('Scheduled · Pickup '), endsWith('1 Main St → 2 Side St')),
      );
      expect(
        state('driver_assigned', at)['activeSubtitle'],
        contains('Scheduled pickup '),
      );
      expect(
        state('started', at)['activeSubtitle'],
        isNot(contains('Scheduled')),
      );
    });
  });
}
