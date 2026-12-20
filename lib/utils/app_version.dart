/// Dotted-numeric app version names ("1.0.4"), compared segment by segment.
///
/// Used by the forced-update gate. Anything that is not 1–4 numeric segments
/// parses as null, and a null on either side means "can't tell" — the gate
/// then does nothing rather than guess.
class AppVersion {
  AppVersion._();

  static final RegExp _shape = RegExp(r'^\d+(\.\d+){0,3}$');

  /// The numeric segments of [raw], or null when it is not a version name.
  /// A pubspec-style build suffix ("1.0.4+12") is ignored.
  static List<int>? parse(Object? raw) {
    if (raw is! String) return null;
    var s = raw.trim();
    final plus = s.indexOf('+');
    if (plus >= 0) s = s.substring(0, plus);
    if (!_shape.hasMatch(s)) return null;
    final parts = <int>[];
    for (final seg in s.split('.')) {
      final n = int.tryParse(seg);
      if (n == null) return null;
      parts.add(n);
    }
    return parts;
  }

  /// <0 when [a] is older than [b], 0 when equal, >0 when newer; null when
  /// either is unparsable. Missing segments count as 0 (1.2 == 1.2.0), and
  /// segments compare as numbers (1.0.4 < 1.0.10).
  static int? compare(Object? a, Object? b) {
    final x = parse(a);
    final y = parse(b);
    if (x == null || y == null) return null;
    final len = x.length > y.length ? x.length : y.length;
    for (var i = 0; i < len; i++) {
      final xi = i < x.length ? x[i] : 0;
      final yi = i < y.length ? y[i] : 0;
      if (xi != yi) return xi < yi ? -1 : 1;
    }
    return 0;
  }

  /// True only when both parse and [current] is strictly older than [target].
  static bool isOlder(Object? current, Object? target) {
    final c = compare(current, target);
    return c != null && c < 0;
  }
}
