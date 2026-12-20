import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/document_banner_plan.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';

final _now = DateTime(2026, 10, 4, 15, 30);

DriverDocumentStatus _doc(
  String type,
  int daysAhead, {
  String label = '',
  String? vehicleId,
  DateTime? now,
}) {
  final base = now ?? _now;
  final day = DateTime(base.year, base.month, base.day + daysAhead, 23, 59, 59);
  return DriverDocumentStatus.tryParse(
    {'key': type, 'label': label, 'expiry_date': day.toIso8601String()},
    now: base,
    vehicleId: vehicleId,
  )!;
}

void main() {
  group('tryParse', () {
    test("a checklist row (the API's real shape)", () {
      final s = DriverDocumentStatus.tryParse(
        {
          'key': 'drivers_license',
          'label': "Driver's licence",
          'uploaded': true,
          'status': 'approved',
          'expiry_date': '2026-10-16T23:59:59',
        },
        now: _now,
      )!;
      expect(s.type, 'drivers_license');
      expect(s.label, "Driver's licence");
      expect(s.expiresAt, DateTime(2026, 10, 16, 23, 59, 59));
      expect(s.daysRemaining, 12);
      expect(s.vehicleId, isNull);
    });

    test("the brief's shape: type / expires_at; days are counted from the date", () {
      final s = DriverDocumentStatus.tryParse(
        {'type': 'insurance', 'expires_at': '2026-10-09T00:00:00', 'days_remaining': 99},
        now: _now,
      )!;
      expect(s.type, 'insurance');
      expect(s.daysRemaining, 5); // not the 99 the payload claimed
    });

    test('a vehicle id can come from the caller or the row', () {
      expect(
        DriverDocumentStatus.tryParse(
          {'key': 'registration', 'expiry_date': '2026-11-01'},
          now: _now,
          vehicleId: 'v1',
        )!.vehicleId,
        'v1',
      );
      expect(
        DriverDocumentStatus.tryParse(
          {'key': 'registration', 'expiry_date': '2026-11-01', 'vehicle_id': 'v2'},
          now: _now,
        )!.vehicleId,
        'v2',
      );
    });

    for (final body in <Object?>[
      null,
      'x',
      [],
      <String, Object?>{},
      {'key': 'a'}, // never expires
      {'key': 'a', 'expiry_date': null},
      {'key': 'a', 'expiry_date': 'not a date'},
      {'expiry_date': '2026-10-16'}, // no type
      {'key': '  ', 'expiry_date': '2026-10-16'},
    ]) {
      test('no banner for $body', () => expect(DriverDocumentStatus.tryParse(body, now: _now), isNull));
    }
  });

  group('calendar-day counting', () {
    test('0 on the last valid day, negative after', () {
      expect(_doc('a', 0).daysRemaining, 0);
      expect(_doc('a', -1).daysRemaining, -1);
      expect(_doc('a', 1).daysRemaining, 1);
    });

    test('counts days, not 24 h blocks, across a daylight-saving change', () {
      // Clocks go back on 2026-11-01 (an extra hour that Sunday): 3 calendar
      // days is still 3, however many hours it takes.
      final now = DateTime(2026, 10, 30, 8);
      final s = DriverDocumentStatus.tryParse(
        {'key': 'a', 'expiry_date': '2026-11-02T23:59:59'},
        now: now,
      )!;
      expect(s.daysRemaining, 3);
    });

    test('withDaysFrom recounts at a later time', () {
      final s = _doc('a', 10);
      expect(s.withDaysFrom(DateTime(2026, 10, 9)).daysRemaining, 5);
    });
  });

  group('urgency', () {
    test('boundaries: 31 none, 30 amber, 8 amber, 7 red, 0 red, expired red', () {
      expect(_doc('a', 31).urgency, DocumentUrgency.none);
      expect(_doc('a', 30).urgency, DocumentUrgency.warning);
      expect(_doc('a', 8).urgency, DocumentUrgency.warning);
      expect(_doc('a', 7).urgency, DocumentUrgency.critical);
      expect(_doc('a', 0).urgency, DocumentUrgency.critical);
      expect(_doc('a', -3).urgency, DocumentUrgency.critical);
      expect(_doc('a', -3).isExpired, isTrue);
    });

    test('only amber is dismissible', () {
      expect(_doc('a', 20).isDismissible, isTrue);
      expect(_doc('a', 7).isDismissible, isFalse);
      expect(_doc('a', 40).isDismissible, isFalse);
    });
  });

  group('names and keys', () {
    test('displayLabel: the label, else a tidied key', () {
      expect(_doc('drivers_license', 5, label: "Driver's licence").displayLabel, "Driver's licence");
      expect(_doc('drivers_license', 5).displayLabel, 'Drivers license');
      expect(_doc('x', 5, label: '   ').displayLabel, 'X');
    });

    test('dismissKey is dismissed_doc_{type}_{expires_at}', () {
      final s = DriverDocumentStatus.tryParse(
        {'key': 'drivers_license', 'expiry_date': '2026-10-16T23:59:59'},
        now: _now,
      )!;
      expect(s.expiresOn, '2026-10-16');
      expect(s.dismissKey, 'dismissed_doc_drivers_license_2026-10-16');
    });

    test('a new expiry date is a new key; two cars never share one', () {
      final a = DriverDocumentStatus.tryParse({'key': 'insurance', 'expiry_date': '2026-10-16'}, now: _now, vehicleId: 'v1')!;
      final b = DriverDocumentStatus.tryParse({'key': 'insurance', 'expiry_date': '2026-10-16'}, now: _now, vehicleId: 'v2')!;
      final renewed = DriverDocumentStatus.tryParse({'key': 'insurance', 'expiry_date': '2027-10-16'}, now: _now, vehicleId: 'v1')!;
      expect(a.dismissKey, isNot(b.dismissKey));
      expect(a.dismissKey, isNot(renewed.dismissKey));
    });

    test('toJson round-trips through tryParse', () {
      final s = _doc('insurance', 12, label: 'Insurance', vehicleId: 'v1');
      final back = DriverDocumentStatus.tryParse(s.toJson(), now: _now)!;
      expect(back, s);
    });
  });

  group('planDocumentBanners', () {
    test('only documents inside 30 days, most urgent first, at most two', () {
      final plan = planDocumentBanners(
        statuses: [_doc('far', 90), _doc('b', 20), _doc('c', 3), _doc('d', 12), _doc('e', 31)],
        now: _now,
        isDismissed: (_) => false,
      );
      expect(plan.map((s) => s.type), ['c', 'd']);
    });

    test('an expired document leads', () {
      final plan = planDocumentBanners(
        statuses: [_doc('a', 2), _doc('exp', -4), _doc('c', 25)],
        now: _now,
        isDismissed: (_) => false,
      );
      expect(plan.map((s) => s.type), ['exp', 'a']);
    });

    test('a dismissed amber banner is skipped and the next one moves up', () {
      final plan = planDocumentBanners(
        statuses: [_doc('a', 10), _doc('b', 20), _doc('c', 25)],
        now: _now,
        isDismissed: (s) => s.type == 'a',
      );
      expect(plan.map((s) => s.type), ['b', 'c']);
    });

    test('a red banner is never filtered, even if "dismissed"', () {
      final plan = planDocumentBanners(
        statuses: [_doc('a', 3)],
        now: _now,
        isDismissed: (_) => true,
      );
      expect(plan.map((s) => s.type), ['a']);
    });

    test('days are recounted at plan time', () {
      final stale = _doc('a', 40); // none today...
      final plan = planDocumentBanners(
        statuses: [stale],
        now: _now.add(const Duration(days: 20)), // ...amber in 20 days
        isDismissed: (_) => false,
      );
      expect(plan.single.daysRemaining, 20);
    });

    test('ties break by name; an empty list gives an empty plan', () {
      final plan = planDocumentBanners(
        statuses: [_doc('z', 5, label: 'Zeta'), _doc('a', 5, label: 'Alpha')],
        now: _now,
        isDismissed: (_) => false,
      );
      expect(plan.map((s) => s.displayLabel), ['Alpha', 'Zeta']);
      expect(planDocumentBanners(statuses: const [], now: _now, isDismissed: (_) => false), isEmpty);
    });

    test('max is respected', () {
      final plan = planDocumentBanners(
        statuses: [_doc('a', 1), _doc('b', 2), _doc('c', 3)],
        now: _now,
        isDismissed: (_) => false,
        max: 1,
      );
      expect(plan.length, 1);
    });
  });
}
