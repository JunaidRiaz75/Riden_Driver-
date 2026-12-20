import 'package:riden_driver_app/utils/money_format.dart';

/// The `tip_received` push: `{type, amount, currency, ride_id}`.
///
/// FCM data values are always strings, so [amount] arrives as "5.00" — and a
/// malformed or missing one must not stop the driver being thanked, only the
/// figure being shown ([hasAmount]).
class TipReceived {
  const TipReceived({
    required this.amount,
    required this.currency,
    required this.rideId,
  });

  /// Null when the payload had no usable positive amount.
  final double? amount;

  /// ISO code, upper case; empty when the push carried none (shown in the
  /// driver's market currency).
  final String currency;
  final String rideId;

  bool get hasAmount => amount != null;

  /// "$5.00", or null with no amount.
  String? get amountLabel =>
      amount == null ? null : '${tipCurrencySymbol(currency)}${amount!.toStringAsFixed(2)}';

  factory TipReceived.fromData(Map<String, dynamic> data) {
    final amount = _parseAmount(data['amount']);
    final rawCurrency = data['currency']?.toString().trim().toUpperCase() ?? '';
    return TipReceived(
      amount: amount,
      currency: rawCurrency,
      rideId: data['ride_id']?.toString().trim() ?? '',
    );
  }

  /// Two pushes for the same tip (foreground + tapped-from-notification) are
  /// the same event.
  String get key => '$rideId|${amount?.toStringAsFixed(2) ?? ''}';

  @override
  String toString() => 'TipReceived($amountLabel $currency, ride $rideId)';
}

/// The symbol shown before a tip amount: the tip's currency, else the
/// driver's market currency (shared money format: CAD → "C$").
String tipCurrencySymbol(String currency) => moneySymbol(currency);

double? _parseAmount(Object? raw) {
  if (raw == null) return null;
  if (raw is num) return raw.isFinite && raw > 0 ? raw.toDouble() : null;
  var text = raw.toString().trim();
  // A tip is never negative; do not let "-3" read as 3.
  if (text.startsWith('-')) return null;
  // "5,50" (comma as the decimal mark) -> "5.50".
  if (text.contains(',') && !text.contains('.')) text = text.replaceAll(',', '.');
  // "$5.00", "CAD 5" — keep only the digits and the decimal point.
  final cleaned = text.replaceAll(RegExp(r'[^0-9.]'), '');
  if (cleaned.isEmpty) return null;
  final n = double.tryParse(cleaned);
  return (n != null && n.isFinite && n > 0) ? n : null;
}
