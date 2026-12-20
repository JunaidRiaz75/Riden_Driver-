import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The currency of the driver's market (the ISO code GET /markets returns
/// for it, e.g. "CAD" for Winnipeg / Vancouver).
///
/// Money is shown in the record's own `currency` when the API sends one;
/// this is the fallback when it doesn't, so a driver always sees their
/// market's currency — CAD only in a Canadian market — instead of a
/// hard-coded "C$". Learned from the market lookup in `authed_http.dart`
/// and kept across launches.
class MarketCurrency {
  MarketCurrency._();

  static const _prefsKey = 'driver_market_currency';

  static String? _code;

  /// The market's ISO code, upper-case; null until the market is known.
  static String? get code => _code;

  /// Restores the code saved by an earlier session. Never throws.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = _normalise(prefs.getString(_prefsKey));
      if (saved != null) _code = saved;
    } catch (_) {}
  }

  /// Records [code] as the driver's market currency (ignores blanks).
  static Future<void> remember(String? code) async {
    final c = _normalise(code);
    if (c == null || c == _code) return;
    _code = c;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, c);
    } catch (_) {}
  }

  @visibleForTesting
  static void setForTest(String? code) => _code = _normalise(code);

  static String? _normalise(String? code) {
    final c = (code ?? '').trim().toUpperCase();
    return c.isEmpty ? null : c;
  }
}
