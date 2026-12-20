import 'package:flutter/foundation.dart';

/// How urgent an expiry chip is.
enum ExpiryTone { warning, critical, expired }

/// The "Expires in N days" / "Expired" chip on a document row.
@immutable
class ExpiryChip {
  final String label;
  final ExpiryTone tone;
  final int daysLeft;

  const ExpiryChip({
    required this.label,
    required this.tone,
    required this.daysLeft,
  });

  @override
  String toString() => 'ExpiryChip($label, $tone)';
}

/// Pure expiry logic for the Documents sheet — no widgets, no clock of its
/// own (every function takes `now`), so it is unit-tested directly.
///
/// The backend stores a document's expiry as the END of its last valid
/// calendar day in the driver's market ("valid until 14 Mar" = 14 Mar
/// 23:59:59) and returns it without a timezone. The calendar day is what
/// matters, so days are counted between dates, never between instants.
class DocumentExpiry {
  const DocumentExpiry._();

  /// Chips start this many days before expiry. Mirrors the backend's default
  /// DOC_EXPIRY_WARN_DAYS / DOC_EXPIRY_CRITICAL_DAYS; purely presentational.
  static const int warnDays = 30;
  static const int criticalDays = 7;

  /// The backend has used a few key names for the date over time (the
  /// driver checklist sends `expiry_date`); accept any of them.
  static const List<String> _keys = [
    'expires_at',
    'expiry_date',
    'expiration_date',
    'valid_until',
  ];

  /// The document's expiry date, or null when it has none / it can't be read
  /// (a missing or garbled value means "never expires", never a false alarm).
  static DateTime? parse(Map<String, dynamic> doc) {
    for (final key in _keys) {
      final raw = doc[key]?.toString().trim() ?? '';
      if (raw.isEmpty || raw == 'null') continue;
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed.toLocal();
    }
    return null;
  }

  /// Whole calendar days from [now]'s date to [expiry]'s date; negative once
  /// the expiry day is over, 0 on the last valid day. Counted on UTC dates so
  /// a daylight-saving change can never shift the answer by a day.
  static int daysUntil(DateTime expiry, {required DateTime now}) {
    final last = DateTime.utc(expiry.year, expiry.month, expiry.day);
    final today = DateTime.utc(now.year, now.month, now.day);
    return last.difference(today).inDays;
  }

  /// The chip for a document, or null when there is nothing to say (no
  /// expiry date, or it is further away than [warnDays]).
  static ExpiryChip? chip(
    DateTime? expiry, {
    required DateTime now,
    int warnDays = DocumentExpiry.warnDays,
    int criticalDays = DocumentExpiry.criticalDays,
  }) {
    if (expiry == null) return null;
    final days = daysUntil(expiry, now: now);
    if (days < 0) {
      return ExpiryChip(
        label: 'Expired',
        tone: ExpiryTone.expired,
        daysLeft: days,
      );
    }
    if (days > warnDays) return null;
    final label = days == 0
        ? 'Expires today'
        : days == 1
        ? 'Expires in 1 day'
        : 'Expires in $days days';
    return ExpiryChip(
      label: label,
      tone: days <= criticalDays ? ExpiryTone.critical : ExpiryTone.warning,
      daysLeft: days,
    );
  }
}
