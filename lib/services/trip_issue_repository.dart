import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/trip_issue.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

typedef IssueGet = Future<http.Response> Function(Uri url);
typedef IssuePost = Future<http.Response> Function(Uri url, {Object? body});

/// Whether this server has trip-issue reports: `trip_issues_enabled` on the
/// public `GET /config/client-flags`.
///
/// Only the JSON literal `true` shows the entry. A missing key (an older
/// server), a non-200, a timeout or a malformed body hide it — reporting to a
/// server without the endpoint would only fail. A 404/405 from the report
/// endpoint itself that means "no such route / feature off" also hides it
/// for the rest of the session (see [TripIssueRepository.routeMissing]); a
/// per-ride 404 ("Ride not found") does not.
class TripIssueFlag {
  TripIssueFlag._();
  static final TripIssueFlag I = TripIssueFlag._();

  static const Duration ttl = Duration(minutes: 5);

  /// Reads the raw client-flags body. Tests swap it.
  @visibleForTesting
  static Future<Object?> Function() fetcher = _httpFetch;

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  bool? _enabled;
  DateTime? _freshUntil;
  Future<bool>? _inFlight;
  bool _serverLacksEndpoint = false;

  /// Changes whenever the answer may have changed (entries rebuild).
  final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static Future<Object?> _httpFetch() async {
    final res = await http
        .get(
          Uri.parse(ApiConstants.clientFlagsEndpoint),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) {
      throw StateError('client-flags answered ${res.statusCode}');
    }
    return jsonDecode(res.body);
  }

  static bool enabledFrom(Object? body) =>
      body is Map && body['trip_issues_enabled'] == true;

  /// The last known answer without asking (false until one arrives).
  bool get cached => !_serverLacksEndpoint && (_enabled ?? false);

  /// Never throws. A successful answer is cached for [ttl]; a failure is not
  /// cached and reads as "off".
  Future<bool> enabled() {
    if (_serverLacksEndpoint) return Future.value(false);
    final until = _freshUntil;
    final cachedValue = _enabled;
    if (cachedValue != null && until != null && clock().isBefore(until)) {
      return Future.value(cachedValue);
    }
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  Future<bool> _load() async {
    try {
      final value = enabledFrom(await fetcher());
      final changed = value != _enabled;
      _enabled = value;
      _freshUntil = clock().add(ttl);
      if (changed) changes.value++;
      return value;
    } catch (_) {
      return false;
    }
  }

  /// The report endpoint answered 404/405: this server has no reports.
  void markUnavailable() {
    if (_serverLacksEndpoint) return;
    _serverLacksEndpoint = true;
    changes.value++;
  }

  @visibleForTesting
  void resetForTests() {
    _enabled = null;
    _freshUntil = null;
    _inFlight = null;
    _serverLacksEndpoint = false;
    fetcher = _httpFetch;
    clock = DateTime.now;
  }
}

enum TripIssueSubmitStatus {
  /// 200/201: [TripIssueSubmitResult.issue] is the report.
  sent,

  /// 409 TRIP_ISSUE_WINDOW_CLOSED: too long after the trip.
  windowClosed,

  /// 429: too many reports on this ride.
  tooMany,

  /// 404/405: the server has no reports (route missing / feature off).
  unavailable,

  /// 422 or another 4xx with a message — including a per-ride 404
  /// ("Ride not found"), which fails only that report.
  rejected,

  /// Network error, timeout, 5xx.
  failed,
}

class TripIssueSubmitResult {
  const TripIssueSubmitResult(this.status, {this.issue, this.message});

  final TripIssueSubmitStatus status;
  final TripIssue? issue;
  final String? message;

  bool get sent => status == TripIssueSubmitStatus.sent;
}

/// The driver's trip-issue calls. Never throws; logs ids only.
class TripIssueRepository {
  TripIssueRepository({IssueGet? get, IssuePost? post})
    : _get = get ?? _authedGet,
      _post = post ?? _authedPost;

  final IssueGet _get;
  final IssuePost _post;

  static Future<http.Response> _authedGet(Uri url) =>
      authedGet(url, timeout: const Duration(seconds: 8));
  static Future<http.Response> _authedPost(Uri url, {Object? body}) =>
      authedPost(url, body: body, timeout: const Duration(seconds: 12));

  static const int maxDescription = 1000;

  /// Whether a 404/405 means the server has no trip-issue route (or has it
  /// switched off), as opposed to one ride the report can't be filed on.
  ///
  /// Backend (app/api/trip_issues/routes.py, trip_issue_service.py):
  /// - unknown route → FastAPI's `{"detail": "Not Found"}`;
  /// - TRIP_ISSUES_ENABLED=false → `{"detail": "Not found"}`;
  /// - bad / foreign ride id → `{"detail": "Ride not found"}` (per ride).
  /// Anything naming a ride, or a structured `{code, message}` detail, is
  /// a per-ride error. A 405 is always a missing route.
  @visibleForTesting
  static bool routeMissing(int statusCode, Object? detail) {
    if (statusCode == 405) return true;
    if (statusCode != 404) return false;
    if (detail == null) return true;
    if (detail is String) {
      final d = detail.trim().toLowerCase();
      return d.isEmpty || d == 'not found';
    }
    return false;
  }

  /// The API's categories for drivers, else the bundled list.
  Future<List<TripIssueCategory>> categories() async {
    try {
      final res = await _get(
        Uri.parse(
          ApiConstants.tripIssueCategoriesEndpoint,
        ).replace(queryParameters: const {'role': 'driver'}),
      );
      if (res.statusCode == 200) {
        final list = TripIssueCategory.listFrom(jsonDecode(res.body));
        if (list != null) return list;
      }
    } catch (_) {}
    return TripIssueCategory.driverFallback;
  }

  Future<TripIssueSubmitResult> submit(
    String rideId, {
    required String category,
    String description = '',
    bool urgent = false,
    double? latitude,
    double? longitude,
  }) async {
    final text = description.trim();
    final body = <String, dynamic>{
      'category': category,
      if (text.isNotEmpty)
        'description': text.length > maxDescription
            ? text.substring(0, maxDescription)
            : text,
      'urgent': urgent,
      'latitude': ?latitude,
      'longitude': ?longitude,
    };
    http.Response res;
    try {
      res = await _post(
        Uri.parse(ApiConstants.driverRideIssuesEndpoint(rideId)),
        body: jsonEncode(body),
      );
    } catch (_) {
      debugPrint('[trip-issue] $rideId submit failed (network)');
      return const TripIssueSubmitResult(TripIssueSubmitStatus.failed);
    }
    Object? decoded;
    try {
      decoded = jsonDecode(res.body);
    } catch (_) {}
    final detail = decoded is Map ? decoded['detail'] : null;
    final code = detail is Map ? detail['code']?.toString() : null;
    final message = detail is Map
        ? detail['message']?.toString()
        : (detail is String ? detail : null);
    final status = switch (res.statusCode) {
      200 || 201 => TripIssueSubmitStatus.sent,
      404 || 405 when routeMissing(res.statusCode, detail) =>
        TripIssueSubmitStatus.unavailable,
      409 when code == 'TRIP_ISSUE_WINDOW_CLOSED' =>
        TripIssueSubmitStatus.windowClosed,
      429 => TripIssueSubmitStatus.tooMany,
      >= 400 && < 500 => TripIssueSubmitStatus.rejected,
      _ => TripIssueSubmitStatus.failed,
    };
    final issue = status == TripIssueSubmitStatus.sent
        ? TripIssue.fromJson(
            decoded is Map && decoded['issue'] is Map
                ? decoded['issue']
                : decoded,
          )
        : null;
    debugPrint(
      '[trip-issue] $rideId submit -> ${res.statusCode}'
      '${issue == null ? '' : ' (${issue.id})'}',
    );
    if (status == TripIssueSubmitStatus.unavailable) {
      TripIssueFlag.I.markUnavailable();
    }
    return TripIssueSubmitResult(status, issue: issue, message: message);
  }

  /// The driver's own reports, newest first. Null when they can't be read.
  Future<List<TripIssue>?> mine({int limit = 20}) async {
    try {
      final res = await _get(
        Uri.parse(
          ApiConstants.myTripIssuesEndpoint,
        ).replace(queryParameters: {'limit': '$limit'}),
      );
      if (res.statusCode == 404 || res.statusCode == 405) {
        Object? detail;
        try {
          final decoded = jsonDecode(res.body);
          if (decoded is Map) detail = decoded['detail'];
        } catch (_) {}
        if (routeMissing(res.statusCode, detail)) {
          TripIssueFlag.I.markUnavailable();
        }
        return null;
      }
      if (res.statusCode != 200) return null;
      return TripIssue.listFrom(jsonDecode(res.body));
    } catch (_) {
      return null;
    }
  }
}
