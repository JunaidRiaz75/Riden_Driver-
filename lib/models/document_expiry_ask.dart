/// The expiry date the driver types in when uploading a document that has
/// one printed on it (2026-11-29): licence, registration, inspection,
/// abstract / driving record, criminal record check. Never for a photo.
///
/// The server says so per checklist row (`asks_expiry`); an older server
/// doesn't, so the same rule runs on the phone from the key and label.
class DocumentExpiryAsk {
  const DocumentExpiryAsk._();

  /// How far ahead the picker goes.
  static const maxYearsAhead = 20;

  static String _text(Map<String, dynamic> row) =>
      '${row['key'] ?? ''} ${row['label'] ?? ''}'.toLowerCase();

  static const _photo = ['photo', 'face', 'picture'];
  static const _recordCheck = [
    'abstract',
    'driving record',
    'mvr',
    'criminal',
    'police',
    'record check',
    'background',
    'vulnerable',
  ];

  /// Whether this row's upload asks for an expiry date.
  static bool asks(Map<String, dynamic>? row) {
    if (row == null) return false;
    // Riden approved it with no expiry: never ask for a date again.
    if (row['no_expiry'] == true) return false;
    final server = row['asks_expiry'];
    if (server is bool) return server;
    final t = _text(row);
    if (_photo.any(t.contains)) return false;
    if (t.contains('licen') && !t.contains('business')) return true;
    if (t.contains('registration') || t.contains('inspection')) return true;
    return _recordCheck.any(t.contains);
  }

  /// A record check or abstract: its "expiry" is the valid-until date.
  static bool isRecordCheck(Map<String, dynamic>? row) =>
      row != null && _recordCheck.any(_text(row).contains);

  /// The date the driver entered for the current upload, or null.
  static DateTime? submitted(Map<String, dynamic>? row) =>
      parseDate(row?['submitted_expiry_date']);

  /// A `YYYY-MM-DD` (or ISO) value as a plain local date, or null.
  static DateTime? parseDate(Object? raw) {
    final s = raw?.toString().trim();
    if (s == null || s.isEmpty || s == 'null') return null;
    final d = DateTime.tryParse(s);
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// The earliest date the picker offers: today.
  static DateTime firstDate(DateTime now) => _day(now);

  static DateTime lastDate(DateTime now) =>
      DateTime(now.year + maxYearsAhead, now.month, now.day);

  /// The date to start from when re-uploading: the one entered last time,
  /// unless it has passed since (then the driver picks a new one).
  static DateTime? prefill(Map<String, dynamic>? row, DateTime now) {
    final d = submitted(row);
    return (d == null || problem(d, now) != null) ? null : d;
  }

  /// Why [date] can't be sent, or null when it can.
  static String? problem(DateTime? date, DateTime now) {
    if (date == null) return 'Add the expiry date printed on the document.';
    final d = _day(date);
    if (d.isBefore(firstDate(now))) {
      return 'This document has expired. Please upload a current one.';
    }
    if (d.isAfter(lastDate(now))) return 'Please check the expiry date.';
    return null;
  }

  /// The form value: `YYYY-MM-DD`.
  static String format(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
