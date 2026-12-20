import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/models/earnings_record.dart';
import 'package:riden_driver_app/models/payout.dart' show payoutMoney;
import 'package:riden_driver_app/services/earnings_records_repository.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Earnings pushes of Phase K Item 7b:
///
///  * `earnings_adjusted` {ride_id, adjustment_id, amount, currency,
///    reason_code, dispute_until}: the plain-language notice. Open records
///    re-read; foreground shows the notice; a tap opens that ride's record
///    (where the Dispute button is).
///  * the driver's "Trip Completed" ride push, now carrying `driver_earning`,
///    `tip` and `currency` only (never the rider's price). Records re-read and
///    the earnings figures refresh; a tap opens that ride's record.
///
/// Logs ids only.
class EarningsRecordPush {
  const EarningsRecordPush._();

  static const String adjusted = 'earnings_adjusted';

  /// A statement is ready (`deep_link: riden-driver://earnings/statement/{id}`).
  static const String monthlyStatement = 'monthly_statement';

  /// A cancellation was compensated (`deep_link: riden-driver://earnings/records`).
  static const String cancellationComp = 'cancellation_comp';

  static String _kind(Map<String, dynamic> data) =>
      (data['type'] ?? data['event'] ?? '').toString().trim();

  static bool isAdjustment(Map<String, dynamic> data) => _kind(data) == adjusted;

  static bool isStatement(Map<String, dynamic> data) =>
      _kind(data) == monthlyStatement;

  static bool isCancellationComp(Map<String, dynamic> data) =>
      _kind(data) == cancellationComp;

  /// A push that opens the statement or the records list.
  static bool isLinkKind(Map<String, dynamic> data) =>
      isStatement(data) || isCancellationComp(data);

  /// Where a `monthly_statement` / `cancellation_comp` push goes: the
  /// `deep_link` (`riden-driver://earnings/statement/{id}`, `.../records`)
  /// when it reads, else the push's type. Null for anything else.
  static EarningsLink? linkOf(Map<String, dynamic> data) {
    final uri = Uri.tryParse(_str(data['deep_link']) ?? '');
    if (uri != null && uri.scheme == 'riden-driver' && uri.host == 'earnings') {
      final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
      if (parts.isNotEmpty && parts.first == 'statement') {
        return EarningsLink.statement(parts.length > 1 ? parts[1] : null);
      }
      if (parts.isNotEmpty && parts.first == 'records') {
        return const EarningsLink.records();
      }
    }
    if (isStatement(data)) {
      return EarningsLink.statement(_str(data['statement_id']));
    }
    if (isCancellationComp(data)) return const EarningsLink.records();
    return null;
  }

  /// The month a statement is about: a `month` / `period` / `date` in the
  /// push, else the id when it is `yyyy-MM[-dd]`, else last month (a monthly
  /// statement is about a month that has ended). First of that month.
  static DateTime statementMonth(
    Map<String, dynamic> data,
    String? id, {
    DateTime? now,
  }) {
    for (final raw in [
      data['month'],
      data['period'],
      data['period_start'],
      data['date'],
      id,
    ]) {
      final m = RegExp(r'^(\d{4})-(\d{2})').firstMatch(_str(raw) ?? '');
      if (m == null) continue;
      final month = int.parse(m.group(2)!);
      if (month >= 1 && month <= 12) return DateTime(int.parse(m.group(1)!), month, 1);
    }
    final at = now ?? DateTime.now();
    return DateTime(at.year, at.month - 1, 1);
  }

  /// A ride push (no `type`) for a finished trip that carries the driver's
  /// earning.
  static bool isCompletion(Map<String, dynamic> data) {
    final kind = _kind(data);
    if (kind.isNotEmpty && kind != 'ride' && !kind.startsWith('ride')) return false;
    final status = (data['status'] ?? '').toString().toLowerCase();
    final finished = status == 'completed' || status.contains('ended');
    return finished && data['driver_earning'] != null && _str(data['ride_id']) != null;
  }

  static String? _str(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty || s == 'null' ? null : s;
  }

  static double? _num(Object? v) =>
      v is num ? v.toDouble() : double.tryParse(v?.toString().trim() ?? '');

  /// Opens one ride's earnings record. Registered by HomeScreen while it is
  /// on screen; null otherwise.
  static void Function(String rideId)? openRecord;

  /// Opens the statement (month tab) at [month]. Registered by HomeScreen
  /// while it is on screen; null otherwise.
  static void Function(DateTime month)? openStatement;

  /// Opens the trip records list. Registered by HomeScreen.
  static void Function()? openRecords;

  /// Refreshes the earnings figures (EarningController). Tests swap it.
  static void Function()? refreshEarnings;

  /// Shows the notice. Tests swap it.
  @visibleForTesting
  static void Function(String title, String message) notice = _snackbar;

  static void _snackbar(String title, String message) {
    RidenSnackbar.success(title: title, message: message, playFeedback: false);
    RidenSnackbar.playStatusChangeSound();
  }

  /// "You earned $18.40. Tip: $3.00." from a completion push's data;
  /// null without `driver_earning`. Reads nothing but the driver's keys.
  static String? completionMessage(Map<String, dynamic> data) {
    final earned = _num(data['driver_earning']);
    if (earned == null) return null;
    final cur = _str(data['currency']);
    final tip = _num(data['tip']);
    var msg = 'You earned ${payoutMoney(earned, cur)}.';
    if (tip != null && tip > 0) msg += ' Tip: ${payoutMoney(tip, cur)}.';
    return msg;
  }

  /// The notice's words when the push carried none:
  /// "We deducted $3.20 — earnings correction. …".
  static String adjustmentMessage(Map<String, dynamic> data) {
    final amount = _num(data['amount']);
    if (amount == null) return 'Open your trip records to see what changed.';
    final adj = EarningsAdjustment(
      adjustmentId: _str(data['adjustment_id']) ?? '',
      rideId: _str(data['ride_id']) ?? '',
      amount: amount,
      currency: _str(data['currency']),
      reasonCode: _str(data['reason_code']),
    );
    return "${adj.description}. ${adj.payoutNote} If this doesn't look right, "
        'you can dispute it within 48 hours.';
  }

  static final Set<String> _seen = {};

  /// A `monthly_statement` / `cancellation_comp` push. Records and figures
  /// re-read; a tap (or cold start) opens the statement / records list, the
  /// foreground shows a notice. Returns true when consumed.
  static bool handleLink(
    Map<String, dynamic> data, {
    required bool opened,
    String? title,
    String? body,
    String? messageId,
  }) {
    final link = linkOf(data);
    if (link == null || !isLinkKind(data)) return false;
    debugPrint('[earnings] ${_kind(data)}${opened ? ' (opened)' : ''}');
    if (messageId != null &&
        messageId.isNotEmpty &&
        !_seen.add('${opened ? 'open' : 'notice'}|$messageId')) {
      return true;
    }
    _changed();
    if (opened) {
      if (link.isStatement) {
        openStatement?.call(statementMonth(data, link.id));
      } else {
        openRecords?.call();
      }
      return true;
    }
    final text = (body ?? '').trim();
    final head = (title ?? '').trim();
    try {
      notice(
        head.isNotEmpty
            ? head
            : (link.isStatement
                  ? 'Your statement is ready'
                  : 'Cancellation compensation'),
        text.isNotEmpty
            ? text
            : (link.isStatement
                  ? 'Open your trip records to see it.'
                  : 'See it in your trip records.'),
      );
    } catch (_) {}
    return true;
  }

  static void _changed() {
    EarningsRecordsRepository.changes.value++;
    try {
      refreshEarnings?.call();
    } catch (_) {}
  }

  /// Returns true when [data] was an adjustment notice (consumed). A
  /// completion push is only noted (returns false) so the ride handling that
  /// follows still refreshes the home screen — unless it was a tap, which
  /// opens the ride's record.
  static bool handle(
    Map<String, dynamic> data, {
    required bool opened,
    String? body,
    String? messageId,
  }) {
    final rideId = _str(data['ride_id']);
    if (isAdjustment(data)) {
      debugPrint('[earnings] adjustment ${data['adjustment_id'] ?? '?'}'
          '${opened ? ' (opened)' : ''}');
      // The foreground notice and the tap of that same notification carry
      // one messageId: they dedupe separately (as DocumentExpiryPush does),
      // or the tap after the banner was swallowed.
      if (messageId != null &&
          messageId.isNotEmpty &&
          !_seen.add('${opened ? 'open' : 'notice'}|$messageId')) {
        return true;
      }
      _changed();
      if (opened) {
        if (rideId != null) openRecord?.call(rideId);
        return true;
      }
      final text = (body ?? '').trim();
      try {
        notice('Your earnings were adjusted',
            text.isNotEmpty ? text : adjustmentMessage(data));
      } catch (_) {}
      return true;
    }
    if (isCompletion(data)) {
      _changed();
      if (opened && rideId != null && openRecord != null) {
        openRecord!(rideId);
        return true;
      }
      return false;
    }
    return false;
  }

  @visibleForTesting
  static void resetForTests() {
    _seen.clear();
    openRecord = null;
    openStatement = null;
    openRecords = null;
    refreshEarnings = null;
    notice = _snackbar;
  }
}

/// Where an earnings push points.
@immutable
class EarningsLink {
  const EarningsLink.records() : isStatement = false, id = null;
  const EarningsLink.statement(this.id) : isStatement = true;

  final bool isStatement;

  /// The statement id from the link, if any.
  final String? id;
}
