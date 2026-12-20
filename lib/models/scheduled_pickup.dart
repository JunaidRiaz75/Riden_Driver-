import 'package:intl/intl.dart';

/// A ride the rider booked ahead (`scheduled_at`, UTC ISO-8601). The server
/// offers it to drivers about 30 minutes before pickup, as a normal request;
/// these helpers let the cards say when the rider expects the car.
///
/// Null / missing / unreadable `scheduled_at` = an on-demand ride, and every
/// card looks exactly as before.
class ScheduledPickup {
  ScheduledPickup._();

  /// `scheduled_at` as a UTC instant; null when absent, blank or not a
  /// date. A timestamp without a zone is read as UTC (the API writes UTC).
  static DateTime? parse(Object? raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    if (s.isEmpty || s.toLowerCase() == 'null') return null;
    final zoned = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(s);
    final parsed = DateTime.tryParse(zoned || !s.contains('T') ? s : '${s}Z');
    return parsed?.toUtc();
  }

  /// The pickup time in the phone's local time: "3:40 PM" when it is
  /// today, "Sat 3:40 PM" within the coming week, "Nov 14 3:40 PM" further
  /// out. [now] is for tests.
  static String time(DateTime at, {DateTime? now}) {
    final local = at.toLocal();
    final today = (now ?? DateTime.now()).toLocal();
    // intl writes a narrow no-break space before AM/PM; a plain space
    // renders the same in Poppins everywhere.
    final clock = DateFormat.jm()
        .format(local)
        .replaceAll(RegExp('[\u202F\u00A0]'), ' ');
    // Calendar days apart, counted on UTC dates so a DST change (a 23 h
    // day) can't make tomorrow read as today.
    final dayDiff = DateTime.utc(local.year, local.month, local.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;
    if (dayDiff == 0) return clock;
    if (dayDiff > 0 && dayDiff < 7) {
      return '${DateFormat.E().format(local)} $clock';
    }
    return '${DateFormat.MMMd().format(local)} $clock';
  }

  /// Offer-card badge: "Scheduled · Pickup 3:40 PM".
  static String offerBadge(DateTime at, {DateTime? now}) =>
      'Scheduled · Pickup ${time(at, now: now)}';

  /// Ride-sheet line: "Scheduled pickup 3:40 PM".
  static String sheetLine(DateTime at, {DateTime? now}) =>
      'Scheduled pickup ${time(at, now: now)}';
}
