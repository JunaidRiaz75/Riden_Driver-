import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/earnings_forecast.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/single_flight.dart';

/// One authenticated GET. The default goes through authed_http (session
/// refresh + one retry on 401); tests pass a fake.
typedef ForecastSend = Future<http.Response> Function(Uri url);

Future<http.Response> _authedSend(Uri url) => authedGet(url);

/// GET /drivers/me/earnings-forecast.
///
/// [fetch] never throws and never returns an error: the card it feeds is a
/// quiet extra, so "no forecast" (null) covers the backend flag being off
/// (404), a signed-out/forbidden/failed request, a timeout and an unreadable
/// body alike. The home screen then simply shows nothing.
///
/// The backend memoises each driver's answer for ten minutes, so there is no
/// point asking more often than [ttl]: a good answer, and a 404 (flag off),
/// are remembered for that long. Failures are not remembered, so the next
/// mount retries.
class EarningsForecastRepository {
  EarningsForecastRepository({
    ForecastSend? send,
    this.ttl = const Duration(minutes: 5),
    DateTime Function()? clock,
  }) : _send = send ?? _authedSend,
       _now = clock ?? DateTime.now;

  static final EarningsForecastRepository I = EarningsForecastRepository();

  final ForecastSend _send;
  final Duration ttl;
  final DateTime Function() _now;
  final SingleFlight<EarningsForecast?> _flight = SingleFlight();

  EarningsForecast? _cached;
  DateTime? _cachedAt;

  static Uri get endpoint => Uri.parse(
    '${ApiConstants.baseUrl.replaceAll('/auth', '')}/drivers/me/earnings-forecast',
  );

  /// Forget what was remembered (sign-out, tests).
  void reset() {
    _cached = null;
    _cachedAt = null;
  }

  Future<EarningsForecast?> fetch({bool force = false}) {
    final at = _cachedAt;
    if (!force && at != null && _now().difference(at) < ttl) {
      return Future.value(_cached);
    }
    return _flight.run(_load);
  }

  Future<EarningsForecast?> _load() async {
    try {
      final res = await _send(endpoint);
      if (res.statusCode == 404) return _remember(null);
      if (res.statusCode != 200) return null;
      return _remember(EarningsForecast.fromJson(jsonDecode(res.body)));
    } catch (_) {
      return null;
    }
  }

  EarningsForecast? _remember(EarningsForecast? value) {
    _cached = value;
    _cachedAt = _now();
    return value;
  }
}
