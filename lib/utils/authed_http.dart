import 'dart:convert';

import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/auth/phone_verification.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/market_currency.dart';
import 'package:riden_driver_app/utils/single_flight.dart';

/// Authenticated requests that recover from an expired access token: on a 401
/// the session is refreshed (AuthController.refreshToken) and the request is
/// retried once — the same recovery VehicleController.fetchMyVehicle does.
Future<http.Response> authedGet(
  Uri url, {
  Duration timeout = const Duration(seconds: 12),
}) =>
    _send((h) => http.get(url, headers: h), timeout);

Future<http.Response> authedPost(
  Uri url, {
  Object? body,
  Duration timeout = const Duration(seconds: 15),
  Map<String, String>? headers,
}) =>
    _send(
      (h) => http.post(url, headers: {...h, ...?headers}, body: body),
      timeout,
    );

Future<http.Response> authedPut(
  Uri url, {
  Object? body,
  Duration timeout = const Duration(seconds: 15),
}) =>
    _send((h) => http.put(url, headers: h, body: body), timeout);

Future<http.Response> authedPatch(
  Uri url, {
  Object? body,
  Duration timeout = const Duration(seconds: 15),
}) =>
    _send((h) => http.patch(url, headers: h, body: body), timeout);

Future<http.Response> authedDelete(
  Uri url, {
  Duration timeout = const Duration(seconds: 12),
}) =>
    _send((h) => http.delete(url, headers: h), timeout);

Future<http.Response> _send(
  Future<http.Response> Function(Map<String, String> headers) call,
  Duration timeout,
) async {
  final auth = Get.find<AuthController>();
  Map<String, String> headers() => {
        'Authorization': 'Bearer ${auth.token.value}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };
  var res = await call(headers()).timeout(timeout);
  if (res.statusCode == 401 && await auth.refreshToken()) {
    res = await call(headers()).timeout(timeout);
  }
  // 403 PHONE_NOT_VERIFIED (server switch on): open the mandatory phone
  // check. The caller still gets the response.
  if (res.statusCode == 403) PhoneVerification.report(res.statusCode, res.body);
  return res;
}

/// Device-abbreviation guess at the driver's IANA zone (Riden runs in
/// Vancouver and Winnipeg). Only the fallback for [driverTimezone] — the
/// abbreviation is unreliable (phones may report long/offset names, and CST is
/// ambiguous), so null when it can't be told.
String? localTimezoneName() {
  switch (DateTime.now().timeZoneName) {
    case 'PST':
    case 'PDT':
      return 'America/Vancouver';
    case 'CST':
    case 'CDT':
      return 'America/Winnipeg';
  }
  return null;
}

// In-memory caches for [driverTimezone]: market id -> IANA zone, and the
// market id a city name resolved to (for drivers with no stored market id).
final Map<String, String> _timezoneByMarketId = {};
final Map<String, String> _marketIdByCity = {};

/// IANA zone of the driver's market, read from the backend Market's
/// `timezone`. The market is the driver's stored market id, else the market
/// whose city matches the driver's saved city (same resolution as the
/// documents screen). Cached per market id; falls back to
/// [localTimezoneName] when the market can't be resolved. Null if unknown —
/// the API then falls back to UTC day boundaries.
Future<String?> driverTimezone() async {
  String marketId = '';
  String city = '';
  if (Get.isRegistered<AuthController>()) {
    final auth = Get.find<AuthController>();
    marketId = auth.driverMarketId.value;
    city = auth.userCity.value;
  }
  if (marketId.isEmpty && city.isNotEmpty) {
    marketId = _marketIdByCity[city] ?? '';
  }
  final cached = _timezoneByMarketId[marketId];
  if (cached != null) return cached;

  final failedAt = _timezoneLookupFailedAt;
  final recentlyFailed = failedAt != null &&
      DateTime.now().difference(failedAt) < const Duration(seconds: 60);
  if ((marketId.isNotEmpty || city.isNotEmpty) && !recentlyFailed) {
    final tz = await _timezoneFlight.run(() => _lookupMarketTimezone(marketId, city));
    if (tz != null) return tz;
    _timezoneLookupFailedAt = DateTime.now();
  }
  return localTimezoneName();
}

/// One GET of the public markets list, shared by concurrent callers.
final _timezoneFlight = SingleFlight<String?>();
DateTime? _timezoneLookupFailedAt;

Future<String?> _lookupMarketTimezone(String marketId, String city) async {
  try {
    final res = await http
        .get(Uri.parse(ApiConstants.marketsEndpoint))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 200) {
      final markets = json.decode(res.body);
      if (markets is List) {
        for (final m in markets) {
          if (m is! Map) continue;
          final id = m['id']?.toString() ?? '';
          final matches = marketId.isNotEmpty
              ? id == marketId
              : m['city']?.toString() == city;
          if (!matches) continue;
          // The same row carries the market's currency — the fallback for
          // money the API sends without a code (see money_format.dart).
          MarketCurrency.remember(m['currency']?.toString());
          final tz = m['timezone']?.toString() ?? '';
          if (id.isNotEmpty && tz.isNotEmpty) {
            _timezoneByMarketId[id] = tz;
            if (city.isNotEmpty) _marketIdByCity[city] = id;
            return tz;
          }
          break;
        }
      }
    }
  } catch (_) {}
  return null;
}
