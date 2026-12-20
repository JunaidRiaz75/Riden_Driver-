import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Menu/Document/document_expiry.dart';

/// The Documents sheet's "Expires in N days" / "Expired" chip, with an
/// injected clock. The backend stores expiry as the end of the last valid
/// calendar day (23:59:59), so days are counted between dates.
void main() {
  final today = DateTime(2026, 10, 3, 9, 30);
  DateTime endOfDay(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59);
  DateTime inDays(int n) => endOfDay(DateTime(2026, 10, 3 + n));

  group('daysUntil', () {
    test('counts calendar days, not 24-hour blocks', () {
      expect(DocumentExpiry.daysUntil(inDays(0), now: today), 0);
      expect(DocumentExpiry.daysUntil(inDays(1), now: today), 1);
      expect(DocumentExpiry.daysUntil(inDays(30), now: today), 30);
      // 23:00 tonight vs an expiry of 23:59:59 tonight is still "today".
      expect(
        DocumentExpiry.daysUntil(inDays(0), now: DateTime(2026, 10, 3, 23)),
        0,
      );
      // just after midnight the day is over
      expect(
        DocumentExpiry.daysUntil(inDays(0), now: DateTime(2026, 10, 4, 0, 5)),
        -1,
      );
    });

    test('a daylight-saving change never shifts the count', () {
      // 1 Nov 2026 is when North America falls back; counting local midnights
      // as instants would give 29 here.
      expect(
        DocumentExpiry.daysUntil(
          endOfDay(DateTime(2026, 11, 30)),
          now: DateTime(2026, 11, 1, 8),
        ),
        29,
      );
      expect(
        DocumentExpiry.daysUntil(
          endOfDay(DateTime(2026, 4, 1)),
          now: DateTime(2026, 3, 1, 8),
        ),
        31,
      );
    });
  });

  group('chip', () {
    String? label(int n) => DocumentExpiry.chip(inDays(n), now: today)?.label;

    test('nothing to show with no expiry date', () {
      expect(DocumentExpiry.chip(null, now: today), isNull);
    });

    test('nothing to show until the warning window opens', () {
      expect(label(31), isNull);
      expect(label(365), isNull);
    });

    test('"Expires in N days" inside the window', () {
      expect(label(30), 'Expires in 30 days');
      expect(label(8), 'Expires in 8 days');
      expect(label(2), 'Expires in 2 days');
    });

    test('singular day, and the last valid day', () {
      expect(label(1), 'Expires in 1 day');
      expect(label(0), 'Expires today');
    });

    test('"Expired" once the expiry day is over', () {
      expect(label(-1), 'Expired');
      expect(label(-400), 'Expired');
    });

    test('tone: warning, then critical in the last week, then expired', () {
      ExpiryTone? tone(int n) =>
          DocumentExpiry.chip(inDays(n), now: today)?.tone;
      expect(tone(30), ExpiryTone.warning);
      expect(tone(8), ExpiryTone.warning);
      expect(tone(7), ExpiryTone.critical);
      expect(tone(0), ExpiryTone.critical);
      expect(tone(-1), ExpiryTone.expired);
    });

    test('the clock moves the chip, nothing else does', () {
      final expiry = inDays(10);
      expect(
        DocumentExpiry.chip(expiry, now: DateTime(2026, 10, 3))?.label,
        'Expires in 10 days',
      );
      expect(
        DocumentExpiry.chip(expiry, now: DateTime(2026, 10, 12))?.label,
        'Expires in 1 day',
      );
      expect(
        DocumentExpiry.chip(expiry, now: DateTime(2026, 10, 14))?.label,
        'Expired',
      );
    });

    test('the window is a parameter, not a constant', () {
      expect(
        DocumentExpiry.chip(inDays(45), now: today, warnDays: 60)?.label,
        'Expires in 45 days',
      );
      expect(DocumentExpiry.chip(inDays(10), now: today, warnDays: 5), isNull);
    });
  });

  group('parse', () {
    test('reads the date from any of the keys the backend has used', () {
      for (final key in [
        'expires_at',
        'expiry_date',
        'expiration_date',
        'valid_until',
      ]) {
        final d = DocumentExpiry.parse({key: '2026-12-15T23:59:59'});
        expect(d, isNotNull, reason: key);
        expect([d!.year, d.month, d.day], [2026, 12, 15], reason: key);
      }
    });

    test('a vehicle document (expiry_date only) now gets a date', () {
      // Vehicle checklist rows come straight from the API; the sheet only
      // looked at `expires_at`, so they never showed a chip.
      final doc = <String, dynamic>{
        'key': 'vehicle_insurance',
        'expiry_date': '2026-10-10T23:59:59',
      };
      final chip = DocumentExpiry.chip(DocumentExpiry.parse(doc), now: today);
      expect(chip?.label, 'Expires in 7 days');
    });

    test('missing, blank, null-ish or garbled means "never expires"', () {
      expect(DocumentExpiry.parse({}), isNull);
      expect(DocumentExpiry.parse({'expires_at': null}), isNull);
      expect(DocumentExpiry.parse({'expires_at': ''}), isNull);
      expect(DocumentExpiry.parse({'expires_at': 'null'}), isNull);
      expect(DocumentExpiry.parse({'expires_at': 'soon'}), isNull);
    });

    test('falls through to the next key when one is blank', () {
      final d = DocumentExpiry.parse({
        'expires_at': '',
        'expiry_date': '2027-01-02T23:59:59',
      });
      expect([d!.year, d.month, d.day], [2027, 1, 2]);
    });
  });
}
