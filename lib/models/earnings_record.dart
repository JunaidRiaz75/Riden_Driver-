/// The driver's per-ride earnings records and statements (Phase K Item 7b):
///   GET /driver-earnings/records?start_date&end_date&page&limit
///   GET /driver-earnings/records/{ride_id}     (+ adjustments[])
///   GET /driver-earnings/statement?period=week|month&date=YYYY-MM-DD
///
/// Net + tip only: every parser here reads a fixed list of the driver's own
/// keys (driver_earning, tip, adjustments_total, total_earned, …). A payload
/// that still carried a passenger amount (an older server, a scrub
/// regression) has nothing here that would read it. Pure Dart, unit-tested.
library;

import 'package:riden_driver_app/models/payout.dart' show payoutMoney;

double _num(Object? v) =>
    v is num ? v.toDouble() : (double.tryParse(v?.toString() ?? '') ?? 0);

int _int(Object? v) =>
    v is num ? v.toInt() : (int.tryParse(v?.toString() ?? '') ?? 0);

String? _str(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty || s == 'null' ? null : s;
}

DateTime? _time(Object? v) {
  final s = _str(v);
  if (s == null) return null;
  // The API's datetimes are UTC; a naive one is read as UTC too.
  final hasZone = s.endsWith('Z') || RegExp(r'[+-]\d\d:?\d\d$').hasMatch(s);
  return DateTime.tryParse(hasZone || s.length <= 10 ? s : '${s}Z')?.toLocal();
}

/// The adjustment reason in the driver's words. Never "fare": the driver
/// app does not talk about the rider's price (Amendment 3).
String driverAdjustmentReason(String? code) {
  switch (code) {
    case 'fare_correction':
      return 'Earnings correction';
    case 'route_issue':
      return 'Route issue';
    case 'wait_time':
      return 'Waiting time';
    case 'toll_correction':
      return 'Toll correction';
    case 'safety_refund':
      return 'Safety refund';
    case 'goodwill':
      return 'Goodwill';
    case 'cleaning_fee':
      return 'Cleaning fee';
    case 'damage':
      return 'Damage fee';
    case 'duplicate_charge':
      return 'Duplicate charge';
    default:
      return 'Other';
  }
}

/// `Dispute = {status: none|open|resolved|rejected, window_ends_at,
/// can_dispute, complaint_id, complaint_number, opened_at, closed_at}`.
class EarningsDispute {
  const EarningsDispute({
    this.status = 'none',
    this.windowEndsAt,
    this.canDispute = false,
    this.complaintId,
    this.complaintNumber,
  });

  final String status;
  final DateTime? windowEndsAt;
  final bool canDispute;
  final String? complaintId;
  final String? complaintNumber;

  bool get isNone => status == 'none';

  factory EarningsDispute.fromJson(Object? j) {
    if (j is! Map) return const EarningsDispute();
    return EarningsDispute(
      status: (_str(j['status']) ?? 'none').toLowerCase(),
      windowEndsAt: _time(j['window_ends_at']),
      canDispute: j['can_dispute'] == true,
      complaintId: _str(j['complaint_id']),
      complaintNumber: _str(j['complaint_number']),
    );
  }

  EarningsDispute opened({String? complaintId, String? complaintNumber}) =>
      EarningsDispute(
        status: 'open',
        windowEndsAt: windowEndsAt,
        complaintId: complaintId ?? this.complaintId,
        complaintNumber: complaintNumber ?? this.complaintNumber,
      );
}

/// One adjustment to the driver's earnings on a ride.
class EarningsAdjustment {
  const EarningsAdjustment({
    required this.adjustmentId,
    required this.rideId,
    required this.amount,
    this.currency,
    this.reasonCode,
    this.createdAt,
    this.payoutId,
    this.dispute = const EarningsDispute(),
  });

  final String adjustmentId;
  final String rideId;

  /// + added to the driver's earnings, - deducted.
  final double amount;
  final String? currency;
  final String? reasonCode;
  final DateTime? createdAt;
  final String? payoutId;
  final EarningsDispute dispute;

  static EarningsAdjustment? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = _str(j['adjustment_id']);
    if (id == null || j['amount'] == null) return null;
    return EarningsAdjustment(
      adjustmentId: id,
      rideId: _str(j['ride_id']) ?? '',
      amount: _num(j['amount']),
      currency: _str(j['currency']),
      reasonCode: _str(j['reason_code']),
      createdAt: _time(j['created_at']),
      payoutId: _str(j['payout_id']),
      dispute: EarningsDispute.fromJson(j['dispute']),
    );
  }

  EarningsAdjustment withDispute(EarningsDispute d) => EarningsAdjustment(
        adjustmentId: adjustmentId,
        rideId: rideId,
        amount: amount,
        currency: currency,
        reasonCode: reasonCode,
        createdAt: createdAt,
        payoutId: payoutId,
        dispute: d,
      );

  /// "We added $3.20 — waiting time" / "We deducted $3.20 — earnings
  /// correction".
  String get description {
    final verb = amount >= 0 ? 'We added' : 'We deducted';
    return '$verb ${payoutMoney(amount.abs(), currency)} — '
        '${driverAdjustmentReason(reasonCode).toLowerCase()}';
  }

  /// Where it lands.
  String get payoutNote => amount >= 0
      ? 'It will be in your weekly payout.'
      : 'It will show on your weekly payout.';

  bool canDisputeAt(DateTime now) {
    if (!dispute.isNone || !dispute.canDispute) return false;
    final ends = dispute.windowEndsAt;
    return ends != null && now.isBefore(ends);
  }

  Duration? timeLeft(DateTime now) =>
      canDisputeAt(now) ? dispute.windowEndsAt!.difference(now) : null;
}

/// "47 h 12 min left" / "12 min left" / "less than a minute left".
String disputeCountdown(Duration left) {
  final h = left.inHours;
  final m = left.inMinutes.remainder(60);
  if (h > 0) return '$h h ${m.toString().padLeft(2, '0')} min left';
  if (left.inMinutes > 0) return '${left.inMinutes} min left';
  return 'less than a minute left';
}

/// One ride's earnings record (list row), or the detail with its
/// adjustments.
class EarningsRecord {
  const EarningsRecord({
    required this.rideId,
    required this.kind,
    this.settledAt,
    this.currency,
    this.driverEarning = 0,
    this.tip = 0,
    this.adjustmentsTotal = 0,
    this.totalEarned = 0,
    this.payoutId,
    this.onHold = false,
    this.adjustments = const [],
  });

  final String rideId;

  /// trip | cancellation_compensation
  final String kind;
  final DateTime? settledAt;
  final String? currency;
  final double driverEarning;
  final double tip;
  final double adjustmentsTotal;
  final double totalEarned;
  final String? payoutId;

  /// An open dispute holds this ride's line on the weekly payout.
  final bool onHold;
  final List<EarningsAdjustment> adjustments;

  bool get isCancellation => kind == 'cancellation_compensation';

  String get kindLabel => isCancellation ? 'Cancellation compensation' : 'Trip';

  String money(double v) => payoutMoney(v, currency);

  static EarningsRecord? fromJson(Object? j) {
    if (j is! Map) return null;
    final rideId = _str(j['ride_id']);
    if (rideId == null) return null;
    final adj = j['adjustments'];
    return EarningsRecord(
      rideId: rideId,
      kind: _str(j['kind']) ?? 'trip',
      settledAt: _time(j['settled_at']),
      currency: _str(j['currency']),
      driverEarning: _num(j['driver_earning']),
      tip: _num(j['tip']),
      adjustmentsTotal: _num(j['adjustments_total']),
      totalEarned: _num(j['total_earned']),
      payoutId: _str(j['payout_id']),
      onHold: j['on_hold'] == true,
      adjustments: adj is List
          ? adj.map(EarningsAdjustment.fromJson).whereType<EarningsAdjustment>().toList()
          : const [],
    );
  }
}

/// `{items, total, page, limit}`.
class EarningsRecordPage {
  const EarningsRecordPage({
    this.items = const [],
    this.total = 0,
    this.page = 1,
    this.limit = 20,
  });

  final List<EarningsRecord> items;
  final int total;
  final int page;
  final int limit;

  bool get hasMore => page * limit < total;

  factory EarningsRecordPage.fromJson(Object? j) {
    if (j is! Map) return const EarningsRecordPage();
    final items = j['items'];
    return EarningsRecordPage(
      items: items is List
          ? items.map(EarningsRecord.fromJson).whereType<EarningsRecord>().toList()
          : const [],
      total: _int(j['total']),
      page: _int(j['page']) == 0 ? 1 : _int(j['page']),
      limit: _int(j['limit']) == 0 ? 20 : _int(j['limit']),
    );
  }
}

/// `GET /driver-earnings/statement` — a Mon–Sun payout week or a month.
class EarningsStatement {
  const EarningsStatement({
    required this.period,
    this.periodStart,
    this.periodEnd,
    this.currency,
    this.trips = 0,
    this.cancellationCompensations = 0,
    this.driverEarning = 0,
    this.tips = 0,
    this.adjustments = 0,
    this.totalEarned = 0,
    this.onHold = 0,
    this.records = const [],
  });

  /// week | month
  final String period;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final String? currency;
  final int trips;
  final int cancellationCompensations;
  final double driverEarning;
  final double tips;
  final double adjustments;
  final double totalEarned;
  final double onHold;
  final List<EarningsRecord> records;

  String money(double v) => payoutMoney(v, currency);

  static DateTime? _date(Object? v) {
    final s = _str(v);
    return s == null ? null : DateTime.tryParse(s.length >= 10 ? s.substring(0, 10) : s);
  }

  factory EarningsStatement.fromJson(Object? j) {
    final m = j is Map ? j : const {};
    final recs = m['records'];
    return EarningsStatement(
      period: _str(m['period']) ?? 'week',
      periodStart: _date(m['period_start']),
      periodEnd: _date(m['period_end']),
      currency: _str(m['currency']),
      trips: _int(m['trips']),
      cancellationCompensations: _int(m['cancellation_compensations']),
      driverEarning: _num(m['driver_earning']),
      tips: _num(m['tips']),
      adjustments: _num(m['adjustments']),
      totalEarned: _num(m['total_earned']),
      onHold: _num(m['on_hold']),
      records: recs is List
          ? recs.map(EarningsRecord.fromJson).whereType<EarningsRecord>().toList()
          : const [],
    );
  }
}
