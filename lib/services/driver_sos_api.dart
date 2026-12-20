import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

typedef SosPost = Future<http.Response> Function(Uri url,
    {Object? body, Duration timeout});
typedef SosGet = Future<http.Response> Function(Uri url, {Duration timeout});

/// How a driver-SOS call went.
enum SosApiStatus {
  /// 2xx.
  ok,

  /// The server predates the SOS program (404 Not Found / 405 on the route):
  /// use the legacy calls instead.
  legacyServer,

  /// 409 — the cancel window passed, or the incident is already resolved.
  conflict,

  /// 404 for this incident (not ours, or gone).
  gone,

  /// Network error, timeout or any other status: worth retrying.
  failed,
}

class SosApiResult {
  const SosApiResult(this.status, {this.view, this.code, this.httpStatus, this.body});

  final SosApiStatus status;
  final DriverSosView? view;

  /// `detail.code` of an error body (e.g. SOS_CANCEL_WINDOW_PASSED).
  final String? code;
  final int? httpStatus;
  final Map<String, dynamic>? body;

  bool get ok => status == SosApiStatus.ok;
}

/// The driver's SOS endpoints (DESIGN.md §3.1) plus the legacy pair
/// (POST /driver-rides/{id}/sos, POST /sos/report) an older server has.
///
/// Never throws. Logs nothing: the controller logs ids.
class DriverSosApi {
  DriverSosApi({SosPost? post, SosGet? get})
      : _post = post ?? _authedPost,
        _get = get ?? _authedGet;

  final SosPost _post;
  final SosGet _get;

  /// Each attempt of the alert itself gives up after this long, so a retry
  /// can start (DESIGN.md §5.3).
  static const Duration sendTimeout = Duration(seconds: 6);
  static const Duration callTimeout = Duration(seconds: 8);

  static Future<http.Response> _authedPost(Uri url,
          {Object? body, Duration timeout = callTimeout}) =>
      authedPost(url, body: body, timeout: timeout);

  static Future<http.Response> _authedGet(Uri url,
          {Duration timeout = callTimeout}) =>
      authedGet(url, timeout: timeout);

  /// POST /driver/sos. A 404 that is not the framework's "route missing" with
  /// a ride id (the ride is not this driver's any more) is retried once
  /// without the ride: Riden must hear about the driver either way.
  ///
  /// A 422 (a field the server will not take) is never resent unchanged: the
  /// body goes again with the position alone, then with no position at all
  /// (the server falls back to the last position it knows).
  Future<SosApiResult> create({
    String? rideId,
    SosFix? fix,
    required SosSource source,
    String reason = 'Emergency button',
  }) async {
    Future<SosApiResult> post(String? ride, Map<String, dynamic>? position) =>
        _send(() => _post(Uri.parse(ApiConstants.driverSosEndpoint),
            body: jsonEncode({
              'ride_id': ?ride,
              ...?position,
              'reason': reason,
              'source': source.wire,
            }),
            timeout: sendTimeout));
    Future<SosApiResult> send(String? ride) async {
      var r = await post(ride, fix?.toJson());
      if (r.httpStatus == 422 && fix != null) {
        r = await post(ride, fix.toJson(minimal: true));
        if (r.httpStatus == 422) r = await post(ride, null);
      }
      return r;
    }

    var result = await send(rideId);
    if (result.status == SosApiStatus.gone && rideId != null) {
      result = await send(null);
    }
    if (result.status == SosApiStatus.gone) {
      // Without a ride a 404 can only mean the route is missing.
      return SosApiResult(SosApiStatus.legacyServer, httpStatus: result.httpStatus);
    }
    if (!result.ok) return result;
    final view = DriverSosView.fromCreateResponse(result.body);
    if (view == null) return const SosApiResult(SosApiStatus.failed);
    return SosApiResult(SosApiStatus.ok, view: view, httpStatus: result.httpStatus, body: result.body);
  }

  /// GET /driver/sos/active. ok with a null view: no open incident.
  Future<SosApiResult> active() async {
    final r = await _send(() => _get(Uri.parse(ApiConstants.driverSosActiveEndpoint)));
    if (r.status == SosApiStatus.gone) return const SosApiResult(SosApiStatus.legacyServer);
    if (!r.ok) return r;
    return SosApiResult(SosApiStatus.ok,
        view: DriverSosView.fromJson(r.body?['incident']), httpStatus: r.httpStatus);
  }

  /// POST /driver/sos/{id}/location. The body answers
  /// `{accepted, status, acknowledged, assigned}`. A fix with no valid
  /// position is not posted; a 422 is resent once with the position alone.
  Future<SosApiResult> location(String id, SosFix fix) async {
    if (!fix.hasValidPosition) return const SosApiResult(SosApiStatus.failed);
    Future<SosApiResult> post(bool minimal) => _send(() => _post(
          Uri.parse(ApiConstants.driverSosLocationEndpoint(id)),
          body: jsonEncode({
            ...fix.toJson(minimal: minimal),
            if (!minimal && fix.at != null) 'recorded_at': fix.at!.toUtc().toIso8601String(),
          }),
        ));
    final r = await post(false);
    return r.httpStatus == 422 ? post(true) : r;
  }

  /// POST /driver/sos/{id}/cancel — 409 SOS_CANCEL_WINDOW_PASSED after the
  /// window.
  Future<SosApiResult> cancel(String id) => _send(() => _post(
      Uri.parse(ApiConstants.driverSosCancelEndpoint(id)),
      body: jsonEncode({'note': 'Driver cancelled: false alarm'})));

  /// POST /driver/sos/{id}/safe; answers the updated view.
  Future<SosApiResult> safe(String id) async {
    final r = await _send(() => _post(Uri.parse(ApiConstants.driverSosSafeEndpoint(id)),
        body: jsonEncode({'note': "Driver says they're safe"})));
    if (!r.ok) return r;
    return SosApiResult(SosApiStatus.ok, view: DriverSosView.fromJson(r.body), httpStatus: r.httpStatus);
  }

  /// POST /driver/sos/{id}/emergency-call.
  Future<SosApiResult> emergencyCall(String id, String number, DateTime at) =>
      _send(() => _post(Uri.parse(ApiConstants.driverSosEmergencyCallEndpoint(id)),
          body: jsonEncode({'number': number, 'at': at.toUtc().toIso8601String()})));

  /// What the app did before the SOS program: on a ride (with a position)
  /// POST /driver-rides/{id}/sos, falling back to POST /sos/report when that
  /// route is missing or there is no ride. True when Riden was told.
  Future<bool> legacyReport({
    String? rideId,
    SosFix? fix,
    String reason = 'Emergency button',
    Duration timeout = sendTimeout,
  }) async {
    final ride = (rideId == null || rideId.isEmpty || rideId == '0') ? null : rideId;
    try {
      if (ride != null && fix != null) {
        final res = await _post(Uri.parse(ApiConstants.driverRideSosEndpoint(ride)),
            body: jsonEncode({
              'latitude': fix.latitude,
              'longitude': fix.longitude,
              'reason': reason,
            }),
            timeout: timeout);
        if (res.statusCode >= 200 && res.statusCode < 300) return true;
        if (res.statusCode != 404 && res.statusCode != 405) return false;
      }
      final res = await _post(Uri.parse(ApiConstants.sosReportEndpoint),
          body: jsonEncode({
            'ride_id': ?ride,
            if (fix != null) 'latitude': fix.latitude,
            if (fix != null) 'longitude': fix.longitude,
            'reason': reason,
          }),
          timeout: timeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<SosApiResult> _send(Future<http.Response> Function() call) async {
    http.Response res;
    try {
      res = await call();
    } catch (_) {
      return const SosApiResult(SosApiStatus.failed);
    }
    final body = _decode(res.body);
    final code = _code(body);
    final s = res.statusCode;
    if (s >= 200 && s < 300) {
      return SosApiResult(SosApiStatus.ok, httpStatus: s, body: body);
    }
    if (s == 405 || (s == 404 && routeMissing(body))) {
      return SosApiResult(SosApiStatus.legacyServer, httpStatus: s, code: code);
    }
    if (s == 404) return SosApiResult(SosApiStatus.gone, httpStatus: s, code: code);
    if (s == 409) return SosApiResult(SosApiStatus.conflict, httpStatus: s, code: code, body: body);
    return SosApiResult(SosApiStatus.failed, httpStatus: s, code: code);
  }

  /// FastAPI's own "no such route" answer: `{"detail":"Not Found"}` (or an
  /// empty / non-JSON body from a proxy).
  static bool routeMissing(Map<String, dynamic>? body) {
    if (body == null) return true;
    final detail = body['detail'];
    return detail == null || detail == 'Not Found';
  }

  static Map<String, dynamic>? _decode(String raw) {
    if (raw.isEmpty) return null;
    try {
      final v = jsonDecode(raw);
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  static String? _code(Map<String, dynamic>? body) {
    final detail = body?['detail'];
    if (detail is Map) return detail['code']?.toString();
    return null;
  }
}
