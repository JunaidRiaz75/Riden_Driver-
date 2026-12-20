import 'package:riden_driver_app/utils/money_format.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// One waybill read: the payload, or why there isn't one.
@immutable
class WaybillResult {
  /// The `GET /driver-rides/{id}/waybill` body (ride, driver, insurance,
  /// stops, earnings, route_changes); null unless the read succeeded. The
  /// driver copy has no passenger `fare` section.
  final Map<String, dynamic>? data;

  /// 403 WAYBILL_OFFLINE: waybills are an on-duty document, only served
  /// while the driver is online.
  final bool offline;

  /// No trip to show one for (no current ride and no history).
  final bool noRide;

  const WaybillResult({this.data, this.offline = false, this.noRide = false});

  Map<String, dynamic>? section(String name) =>
      data?[name] is Map ? Map<String, dynamic>.from(data![name] as Map) : null;

  /// The trip's stops with what happened at each (`stops: [{address,
  /// status}]`, top level or inside `ride`). Empty when none or not sent.
  List<RideStopModel> get stops {
    final raw = data?['stops'] ?? section('ride')?['stops'];
    return RideStopModel.listFrom(raw);
  }
}

/// The driver copy's `earnings` block (`{currency, driver_earning,
/// driver_earning_estimate, tip, tolls, total_earned}`): the driver's own
/// money only. The passenger's fare, a commission or a percentage is never
/// read or shown (Amendment 3; owner decision 2026-10-26).
@immutable
class WaybillEarnings {
  final String currency;
  final double? driverEarning;
  final double? estimate;
  final double? tip;

  /// The tolls already inside the earning / estimate (shown only above zero).
  final double? tolls;
  final double? totalEarned;

  const WaybillEarnings({
    this.currency = '',
    this.driverEarning,
    this.estimate,
    this.tip,
    this.tolls,
    this.totalEarned,
  });

  static double? _num(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.trim());
    return null;
  }

  /// Null when [section] is missing or carries no amount at all.
  static WaybillEarnings? fromSection(Map<String, dynamic>? section) {
    if (section == null) return null;
    final e = WaybillEarnings(
      currency: (section['currency']?.toString() ?? '').trim().toUpperCase(),
      driverEarning: _num(section['driver_earning']),
      estimate: _num(section['driver_earning_estimate']),
      tip: _num(section['tip']),
      tolls: _num(section['tolls']),
      totalEarned: _num(section['total_earned']),
    );
    if (e.driverEarning == null &&
        e.estimate == null &&
        e.tip == null &&
        e.totalEarned == null) {
      return null;
    }
    return e;
  }

  String money(double v) => formatMoney(v, currency);

  /// The waybill's earnings rows, in order, for the amounts that were sent:
  /// "Your earnings", "Est. earnings" (live rides), "Incl. tolls" (above
  /// zero), "Tip", "Total earned".
  List<(String, String)> get rows => [
        if (driverEarning != null) ('Your earnings', money(driverEarning!)),
        if (estimate != null) ('Est. earnings', money(estimate!)),
        if ((tolls ?? 0) > 0) ('Incl. tolls', money(tolls!)),
        if (tip != null) ('Tip', money(tip!)),
        if (totalEarned != null) ('Total earned', money(totalEarned!)),
      ];
}

/// The insurance block of a waybill (the policy the backend resolves for
/// the ride: vehicle, then driver, then market policy).
@immutable
class WaybillInsurance {
  final String? provider;
  final String? policyNumber;
  final DateTime? validUntil;

  const WaybillInsurance({this.provider, this.policyNumber, this.validUntil});

  static String? _text(dynamic v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty || s == 'null' ? null : s;
  }

  /// Null when [section] is missing or carries no policy at all.
  static WaybillInsurance? fromSection(Map<String, dynamic>? section) {
    if (section == null) return null;
    final provider = _text(section['provider']);
    final policy = _text(section['policy_number']);
    final until = _text(section['valid_until']);
    final validUntil = until == null ? null : DateTime.tryParse(until);
    if (provider == null && policy == null && validUntil == null) return null;
    return WaybillInsurance(
      provider: provider,
      policyNumber: policy,
      validUntil: validUntil,
    );
  }

  /// "2027-03-14" — the calendar day the policy runs to, as written.
  String? get validUntilLabel {
    final d = validUntil;
    if (d == null) return null;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }
}

typedef WaybillGet = Future<http.Response> Function(Uri url);
typedef TimezoneLookup = Future<String?> Function();

Future<http.Response> _authedSend(Uri url) => authedGet(url);

/// Reads a trip's waybill: `GET /driver-rides/{ride_id}/waybill?tz=`.
///
/// The ride id must be the Mongo id string — the app's int `id` is 0 for
/// those, which asked for `/driver-rides/0/waybill` and never loaded. `tz`
/// is the driver's market zone so the ride time on this legal document is
/// local, not UTC.
class WaybillRepository {
  WaybillRepository({WaybillGet? get, TimezoneLookup? timezone})
      : _get = get ?? _authedSend,
        _timezone = timezone ?? driverTimezone;

  final WaybillGet _get;
  final TimezoneLookup _timezone;

  /// The trip a waybill is for: [explicit] when the screen was opened for
  /// one, else the ride in progress, else the most recent one in history.
  static String? resolveRideId({
    String? explicit,
    BookingModel? current,
    List<BookingModel> history = const [],
  }) {
    final e = explicit?.trim() ?? '';
    if (e.isNotEmpty) return e;
    final c = current?.stringId?.trim() ?? '';
    if (c.isNotEmpty) return c;
    for (final b in history) {
      final id = b.stringId?.trim() ?? '';
      if (id.isNotEmpty) return id;
    }
    return null;
  }

  static Uri uri(String rideId, String? tz) {
    final base = Uri.parse(ApiConstants.driverWaybillEndpoint(rideId));
    if (tz == null || tz.isEmpty) return base;
    return base.replace(queryParameters: {...base.queryParameters, 'tz': tz});
  }

  /// Null [rideId] → [WaybillResult.noRide]. Any failure other than the
  /// offline refusal comes back as an empty result.
  Future<WaybillResult> fetch(String? rideId) async {
    if (rideId == null || rideId.isEmpty) {
      return const WaybillResult(noRide: true);
    }
    try {
      String? tz;
      try {
        tz = await _timezone();
      } catch (_) {}
      final res = await _get(uri(rideId, tz));
      if (res.statusCode == 200) {
        final body = json.decode(res.body);
        if (body is Map) {
          return WaybillResult(data: Map<String, dynamic>.from(body));
        }
      } else if (res.statusCode == 403) {
        final body = json.decode(res.body);
        final d = body is Map ? body['detail'] : null;
        if (d is Map && d['code'] == 'WAYBILL_OFFLINE') {
          return const WaybillResult(offline: true);
        }
      }
    } catch (_) {}
    return const WaybillResult();
  }
}

/// `GET /drivers/insurance-certificate`: the driver's own insurance record
/// (provider, policy_number, valid_until, …), or null when the server has no
/// such route yet, nothing is on file (404) or the call fails.
Future<Map<String, dynamic>?> fetchDriverInsurance({WaybillGet? get}) async {
  try {
    final res = await (get ?? _authedSend)(
        Uri.parse(ApiConstants.driverInsuranceCertificateEndpoint));
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body);
    return body is Map<String, dynamic> ? body : null;
  } catch (_) {
    return null;
  }
}
