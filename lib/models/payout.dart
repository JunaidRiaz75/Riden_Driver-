/// Pieces of the driver payout API (`GET /driver-payouts`,
/// `GET /driver-payouts/{id}`) the payout sheets render. Pure Dart so the
/// parsing and query building can be unit tested.
library;

import 'package:riden_driver_app/utils/money_format.dart';

/// [value] as money in [currency] (the API's ISO code, e.g. "CAD"), via the
/// shared formatter: "C$12.50", "-C$3.20". Unparseable → "—".
String payoutMoney(Object? value, String? currency) {
  final amount = value is num ? value : num.tryParse(value?.toString() ?? '');
  if (amount == null) return '—';
  return formatMoney(amount, currency);
}

/// The symbol for [currency]; see [moneySymbol].
String currencySymbol(String? currency) => moneySymbol(currency);

/// A ride's `completed_at` as the driver's LOCAL day, "2026-09-23" — not
/// the UTC day a plain `substring(0, 10)` of the ISO string gives (an
/// evening ride in Winnipeg is already tomorrow in UTC). Server
/// timestamps without a zone designator are UTC. Empty when absent.
String payoutRideDay(Object? completedAt) {
  final s = completedAt?.toString().trim() ?? '';
  if (s.isEmpty) return '';
  if (s.length <= 10) return s; // already a calendar day
  final hasZone = RegExp(r'(z|[+-]\d{2}(:?\d{2})?)$', caseSensitive: false).hasMatch(s);
  final t = DateTime.tryParse(hasZone ? s : '${s}Z');
  if (t == null) return s.substring(0, 10);
  final d = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
}

/// One day's bar on the payout detail chart.
class PayoutChartBar {
  final String label;
  final double amount;
  final int rideCount;

  const PayoutChartBar({
    required this.label,
    required this.amount,
    required this.rideCount,
  });
}

/// The detail response's `chart{bars, max_amount, currency}`.
class PayoutChartData {
  final List<PayoutChartBar> bars;
  final double maxAmount;
  final String? currency;

  const PayoutChartData({
    required this.bars,
    required this.maxAmount,
    this.currency,
  });

  /// Null when the response has no chart or no bars — the sheet then hides
  /// the chart rather than drawing a made-up one.
  static PayoutChartData? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final bars = ((raw['bars'] as List?) ?? const [])
        .whereType<Map>()
        .map((b) => PayoutChartBar(
              label: b['label']?.toString() ?? '',
              amount: (b['amount'] as num?)?.toDouble() ?? 0,
              rideCount: (b['ride_count'] as num?)?.toInt() ?? 0,
            ))
        .toList();
    if (bars.isEmpty) return null;
    final biggest =
        bars.map((b) => b.amount).fold<double>(0, (a, b) => b > a ? b : a);
    final max = (raw['max_amount'] as num?)?.toDouble() ?? 0;
    return PayoutChartData(
      bars: bars,
      // Never let a bar overflow the axis if max_amount ever lags the bars.
      maxAmount: max > biggest ? max : biggest,
      currency: raw['currency']?.toString(),
    );
  }

  /// The y-axis ceiling: [maxAmount] rounded up to a step of 5 ticks, so the
  /// labels are whole numbers ($250, $200 ... $0 for a $231 week).
  double get axisMax {
    if (maxAmount <= 0) return 0;
    final step = _niceStep(maxAmount / 5);
    return step * 5;
  }

  /// Six labels, top to bottom, ending at 0.
  List<double> get axisTicks {
    final top = axisMax;
    if (top <= 0) return const [0];
    return [for (var i = 5; i >= 0; i--) top * i / 5];
  }

  /// [bar]'s height as a fraction of the axis (0..1).
  double heightFactor(PayoutChartBar bar) {
    final top = axisMax;
    if (top <= 0) return 0;
    return (bar.amount / top).clamp(0.0, 1.0);
  }

  static double _niceStep(double raw) {
    for (final s in const [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500]) {
      if (raw <= s) return s.toDouble();
    }
    return (raw / 1000).ceil() * 1000.0;
  }
}

/// Where a held payout's "Fix Issue" button goes (`action.type`).
enum PayoutActionKind { bankDetails, verification, support }

/// A held payout's `action{label, type, target}`.
class PayoutAction {
  final String label;
  final String type;

  const PayoutAction({required this.label, required this.type});

  static PayoutAction? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final type = raw['type']?.toString() ?? '';
    final label = raw['label']?.toString() ?? '';
    if (type.isEmpty && label.isEmpty) return null;
    return PayoutAction(label: label.isEmpty ? 'Fix Issue' : label, type: type);
  }

  /// The screen to open. An unknown type goes to support, who can always
  /// help release a hold.
  PayoutActionKind get kind => payoutActionKind(type);
}

PayoutActionKind payoutActionKind(String type) {
  switch (type) {
    case 'open_bank_details':
      return PayoutActionKind.bankDetails;
    case 'open_verification':
      return PayoutActionKind.verification;
    default: // open_support, or anything newer than this build
      return PayoutActionKind.support;
  }
}

/// The history sheet's sort options (the API's `PayoutSort`), in menu order.
const Map<String, String> payoutSortLabels = {
  'latest_to_old': 'Latest To Old',
  'old_to_latest': 'Old To Latest',
  'highest_amount': 'Highest Amount',
  'lowest_amount': 'Lowest Amount',
};

/// The history sheet's status chips (the API's `PayoutStatus`); null = all.
const Map<String?, String> payoutStatusLabels = {
  null: 'All',
  'scheduled': 'Scheduled',
  'processing': 'Processing',
  'paid': 'Paid',
  'on_hold': 'On Hold',
  'failed': 'Failed',
};

/// `GET /driver-payouts` with the history filters.
Uri payoutHistoryUri(
  String base, {
  String sort = 'latest_to_old',
  DateTime? startDate,
  DateTime? endDate,
  String? status,
  int page = 1,
  int limit = 20,
}) {
  String day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return Uri.parse(base).replace(queryParameters: {
    'sort': sort,
    if (startDate != null) 'start_date': day(startDate),
    if (endDate != null) 'end_date': day(endDate),
    if (status != null && status.isNotEmpty) 'status': status,
    'page': '$page',
    'limit': '$limit',
  });
}

/// Colour token the API sends per payout (`accent`), as the design's colours.
/// Null for an unknown token, so the caller keeps its own fallback.
int? payoutAccentArgb(String? accent) {
  switch (accent) {
    case 'green':
      return 0xFF4CAF50; // Colors.green
    case 'amber':
      return 0xFFFF9800; // Colors.orange
    case 'red':
      return 0xFFFF5252; // Colors.redAccent
    case 'blue':
      return 0xFF2196F3; // Colors.blue
  }
  return null;
}

/// "Includes C$5.00 GST/HST · you remit it" under a payout's amount when it
/// carries GST/HST on the driver's earnings (`gst_amount`, paid because the
/// driver has a GST/HST number on file). Null when there is none, or from an
/// older server; a clawback that took GST back reads as a minus.
String? payoutGstNote(Map? detail) {
  final raw = detail?['gst_amount'];
  final gst = raw is num ? raw : num.tryParse(raw?.toString() ?? '');
  if (gst == null || gst.abs() < 0.005) return null;
  return 'Includes ${payoutMoney(gst, detail?['currency']?.toString())} GST/HST · you remit it';
}
