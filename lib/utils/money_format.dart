/// One money format for every amount the driver app shows.
///
/// The currency always follows the money's market: the record's own ISO
/// code when the API sends one, else the driver's market currency
/// ([MarketCurrency], from GET /markets), else — only before the market is
/// known — the device-location guess ([AppCurrency]). CAD ("C$") is shown
/// for Canadian markets only; nothing defaults to it. The sign goes before
/// the symbol: "-C$3.20", never "C$-3.20".
library;

import 'package:riden_driver_app/utils/app_currency.dart';
import 'package:riden_driver_app/utils/market_currency.dart';

/// The symbol written before an amount in [code] (an ISO code such as
/// "CAD"). A missing code means the driver's market currency.
String moneySymbol(String? code) {
  final c = (code ?? '').trim().toUpperCase();
  if (c.isNotEmpty) return symbolForCurrencyCode(c);
  final market = MarketCurrency.code;
  if (market != null) return symbolForCurrencyCode(market);
  return AppCurrency.symbol;
}

/// The symbol for a known ISO [code]. Unknown codes show the code itself
/// plus a space ("AED 12.00").
String symbolForCurrencyCode(String code) {
  final c = code.trim().toUpperCase();
  switch (c) {
    case 'CAD':
      return r'C$';
    case 'USD':
      return r'$';
    case 'PKR':
      return 'Rs ';
    case 'INR':
      return '₹';
    case 'GBP':
      return '£';
    case 'EUR':
      return '€';
    default:
      return '$c ';
  }
}

/// [value] with [symbol] and two decimals, the sign first: "-C$3.20".
/// A value that rounds to zero never shows a sign.
String formatMoneyWith(num value, String symbol) {
  final digits = value.abs().toStringAsFixed(2);
  final negative = value < 0 && double.parse(digits) != 0;
  return '${negative ? '-' : ''}$symbol$digits';
}

/// [value] in [currency]: "C$12.50", "-C$3.20", "Rs 120.00".
String formatMoney(num value, String? currency) =>
    formatMoneyWith(value, moneySymbol(currency));

/// [value] with an explicit sign: "+C$4.00" / "-C$3.20".
String formatSignedMoney(num value, String? currency) {
  final m = formatMoney(value.abs(), currency);
  return value < 0 && m != formatMoney(0, currency) ? '-$m' : '+$m';
}
