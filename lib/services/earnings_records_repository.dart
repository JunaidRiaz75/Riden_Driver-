import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/earnings_record.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

typedef RecordsGet = Future<http.Response> Function(Uri url);
typedef RecordsPost = Future<http.Response> Function(Uri url, {Object? body});

/// How a records call ended.
enum RecordsStatus {
  ok,

  /// 404 from a list / statement: this server has no 7b records (older
  /// server) — the app keeps today's earnings screens. For one ride's record
  /// it also means "not yours / not found".
  unsupported,

  /// Network / server failure: try again.
  failed,
}

class RecordsResult<T> {
  const RecordsResult.ok(T this.data) : status = RecordsStatus.ok;
  const RecordsResult.unsupported()
      : status = RecordsStatus.unsupported,
        data = null;
  const RecordsResult.failed()
      : status = RecordsStatus.failed,
        data = null;

  final RecordsStatus status;
  final T? data;
}

enum DisputeOutcome { opened, windowClosed, alreadyDisputed, notFound, failed }

class DisputeResult {
  const DisputeResult(this.outcome, {this.complaintId, this.complaintNumber});

  final DisputeOutcome outcome;
  final String? complaintId;
  final String? complaintNumber;

  String get message {
    switch (outcome) {
      case DisputeOutcome.opened:
        return complaintNumber != null
            ? "We've opened a ticket ($complaintNumber). Support will reply in the ticket. "
                "This ride's line is held on your payout until it's settled."
            : "We've opened a ticket. Support will reply in the ticket.";
      case DisputeOutcome.windowClosed:
        return 'The 48-hour dispute window for this adjustment has closed. '
            'You can still contact support from Menu › Support.';
      case DisputeOutcome.alreadyDisputed:
        return 'This adjustment has already been disputed. Support will reply in the ticket.';
      case DisputeOutcome.notFound:
        return "We couldn't find this adjustment.";
      case DisputeOutcome.failed:
        return "We couldn't send your dispute. Please try again.";
    }
  }
}

/// REST client for the driver's earnings records (Phase K Item 7b).
class EarningsRecordsRepository {
  EarningsRecordsRepository({RecordsGet? get, RecordsPost? post, String? apiBase})
      : _get = get ?? ((url) => authedGet(url)),
        _post = post ?? ((url, {body}) => authedPost(url, body: body)),
        _apiBase = apiBase ?? ApiConstants.baseUrl.replaceAll('/auth', '');

  final RecordsGet _get;
  final RecordsPost _post;
  final String _apiBase;

  /// Bumped when an earnings push lands (an adjustment, a completed trip) so
  /// open records screens re-read.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Uri recordsUri({DateTime? start, DateTime? end, int page = 1, int limit = 20}) =>
      Uri.parse('$_apiBase/driver-earnings/records').replace(queryParameters: {
        if (start != null) 'start_date': _date(start),
        if (end != null) 'end_date': _date(end),
        'page': '$page',
        'limit': '$limit',
      });

  Uri recordUri(String rideId) => Uri.parse('$_apiBase/driver-earnings/records/$rideId');

  Uri statementUri(String period, {DateTime? date}) =>
      Uri.parse('$_apiBase/driver-earnings/statement').replace(queryParameters: {
        'period': period,
        if (date != null) 'date': _date(date),
      });

  Uri disputeUri(String rideId, String adjustmentId) =>
      Uri.parse('$_apiBase/rides/$rideId/adjustments/$adjustmentId/dispute');

  Future<RecordsResult<T>> _read<T>(Uri url, T Function(Object? body) parse) async {
    try {
      final res = await _get(url);
      if (res.statusCode == 404 || res.statusCode == 405) {
        return RecordsResult<T>.unsupported();
      }
      if (res.statusCode != 200) return RecordsResult<T>.failed();
      return RecordsResult<T>.ok(parse(jsonDecode(res.body)));
    } catch (e) {
      debugPrint('[earnings-records] ${url.path} failed: ${e.runtimeType}');
      return RecordsResult<T>.failed();
    }
  }

  /// Never throws.
  Future<RecordsResult<EarningsRecordPage>> records(
          {DateTime? start, DateTime? end, int page = 1, int limit = 20}) =>
      _read(recordsUri(start: start, end: end, page: page, limit: limit),
          EarningsRecordPage.fromJson);

  /// Never throws. `unsupported` = not this driver's ride, or an older server.
  Future<RecordsResult<EarningsRecord>> record(String rideId) => _read(
      recordUri(rideId),
      (b) => EarningsRecord.fromJson(b) ?? EarningsRecord(rideId: rideId, kind: 'trip'));

  /// Never throws. [period] is `week` or `month`; [date] picks which one.
  Future<RecordsResult<EarningsStatement>> statement(String period, {DateTime? date}) =>
      _read(statementUri(period, date: date), EarningsStatement.fromJson);

  /// POST /rides/{ride_id}/adjustments/{adjustment_id}/dispute {message?}.
  /// Never throws: every failure is a [DisputeOutcome].
  Future<DisputeResult> dispute(String rideId, String adjustmentId, {String? message}) async {
    final text = message?.trim() ?? '';
    try {
      final res = await _post(disputeUri(rideId, adjustmentId),
          body: jsonEncode({
            if (text.isNotEmpty) 'message': text.length > 2000 ? text.substring(0, 2000) : text,
          }));
      Object? body;
      try {
        body = jsonDecode(res.body);
      } catch (_) {}
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final m = body is Map ? body : const {};
        return DisputeResult(
          DisputeOutcome.opened,
          complaintId: m['complaint_id']?.toString(),
          complaintNumber: m['complaint_number']?.toString(),
        );
      }
      final detail = body is Map ? body['detail'] : null;
      final code = detail is Map ? detail['code']?.toString() : null;
      if (res.statusCode == 409 && code == 'DISPUTE_WINDOW_CLOSED') {
        return const DisputeResult(DisputeOutcome.windowClosed);
      }
      if (res.statusCode == 409 && code == 'ALREADY_DISPUTED') {
        return const DisputeResult(DisputeOutcome.alreadyDisputed);
      }
      if (res.statusCode == 404) return const DisputeResult(DisputeOutcome.notFound);
      return const DisputeResult(DisputeOutcome.failed);
    } catch (_) {
      return const DisputeResult(DisputeOutcome.failed);
    }
  }
}
