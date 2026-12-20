/// Last-resort currency symbol from the device's location (GPS).
///
/// Money follows the market: the record's own `currency`, else the driver's
/// market currency (see `money_format.dart` / `MarketCurrency`). This guess
/// is used only before the market is known. It only changes the SYMBOL —
/// the amount the backend returns (already in local currency) is shown as-is.
class AppCurrency {
  /// Current guess, updated from GPS. A neutral "$" until a fix is known —
  /// never CAD by default; "C$" only for a location in Canada.
  static String symbol = '\$';

  static void updateFromCoords(double lat, double lng) {
    symbol = symbolForCoords(lat, lng);
  }

  static String symbolForCoords(double lat, double lng) {
    // Pakistan
    if (lat >= 23 && lat <= 38 && lng >= 60 && lng <= 78) return 'Rs ';
    // India
    if (lat >= 6 && lat <= 36 && lng >= 68 && lng <= 98) return '₹';
    // United Kingdom / Ireland
    if (lat >= 49 && lat <= 61 && lng >= -11 && lng <= 2) return '£';
    // Canada
    if (lat >= 41 && lat <= 84 && lng >= -142 && lng <= -52) return 'C\$';
    // United States
    if (lat >= 24 && lat <= 50 && lng >= -125 && lng <= -66) return '\$';
    return '\$';
  }
}
