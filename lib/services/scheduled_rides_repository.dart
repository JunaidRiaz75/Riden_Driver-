import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Config/scheduled_reservations_flag.dart';
import 'package:riden_driver_app/models/scheduled_pickup.dart';
import 'package:riden_driver_app/models/scheduled_row.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// What a scheduled-rides call came back with. [value] on success; otherwise
/// [message] is plain copy for the driver and [code] the server's 409 code.
class ScheduledResult<T> {
  const ScheduledResult.ok(this.value)
    : ok = true,
      message = null,
      code = null,
      unavailable = false;
  const ScheduledResult.fail(
    this.message, {
    this.code,
    this.unavailable = false,
  }) : ok = false,
       value = null;

  final bool ok;
  final T? value;
  final String? message;
  final String? code;

  /// 404/405: the server has no scheduled rides (feature off / older API).
  final bool unavailable;
}

/// DELETE /driver-rides/{id}/reserve: `{released: true, strike: bool}`.
class ScheduledRelease {
  const ScheduledRelease({required this.strike});
  final bool strike;
}

/// The driver's scheduled-ride calls (the four routes in the reservations
/// contract), through the app's authed http helper. Never throws; logs ids
/// only.
class ScheduledRidesRepository {
  const ScheduledRidesRepository();

  static const String unavailableMessage =
      "Scheduled rides aren't available right now.";
  static const String networkMessage =
      "Couldn't reach Riden. Check your connection and try again.";
  static const String genericReserveMessage =
      "Couldn't reserve this ride. Pull down to refresh and try again.";
  static const String genericReleaseMessage =
      "Couldn't release this pickup. Try again.";
  static const String genericLoadMessage =
      "Couldn't load scheduled rides. Pull down to try again.";

  /// Plain copy for a 409 `code`. [pausedUntil] fills in the paused date;
  /// an unknown code falls back to the server's own [serverMessage].
  static String messageFor(
    String? code, {
    DateTime? pausedUntil,
    String? serverMessage,
  }) {
    switch (code) {
      case 'RESERVATION_TAKEN':
        return 'Another driver just reserved this ride.';
      case 'RESERVATION_CLOSED':
        return 'This ride is too close to pickup to reserve.';
      case 'RESERVATION_CONFLICT':
        return 'You already have a pickup around that time.';
      case 'RESERVATION_LIMIT':
        return "You've reached the most pickups you can reserve.";
      case 'RESERVATIONS_PAUSED':
        return scheduledPausedMessage(pausedUntil);
      case 'VEHICLE_NOT_ELIGIBLE':
        return "Your active vehicle can't take this ride type.";
    }
    final s = serverMessage?.trim() ?? '';
    return s.isNotEmpty ? s : genericReserveMessage;
  }

  /// `YYYY-MM-DD` for the `day` query (the phone's calendar day).
  static String dayParam(DateTime day) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${day.year}-${two(day.month)}-${two(day.day)}';
  }

  /// Available rides, for one [day] when given.
  Future<ScheduledResult<ScheduledBoard>> available({DateTime? day}) async {
    var uri = Uri.parse(ApiConstants.driverScheduledRidesEndpoint);
    if (day != null) uri = uri.replace(queryParameters: {'day': dayParam(day)});
    return _read(uri, ScheduledBoard.fromJson);
  }

  /// This driver's upcoming reservations.
  Future<ScheduledResult<List<ScheduledRow>>> mine() => _read(
    Uri.parse(ApiConstants.driverScheduledMineEndpoint),
    ScheduledRow.listFrom,
  );

  Future<ScheduledResult<T>> _read<T extends Object>(
    Uri uri,
    T Function(Object? body) parse,
  ) async {
    http.Response res;
    try {
      res = await authedGet(uri, timeout: const Duration(seconds: 10));
    } catch (_) {
      return const ScheduledResult.fail(networkMessage);
    }
    if (_routeMissing(res)) return _unavailable();
    if (res.statusCode != 200) {
      debugPrint('[scheduled] GET ${uri.path} -> ${res.statusCode}');
      return const ScheduledResult.fail(genericLoadMessage);
    }
    try {
      return ScheduledResult.ok(parse(jsonDecode(res.body)));
    } catch (_) {
      return const ScheduledResult.fail(genericLoadMessage);
    }
  }

  /// Reserves [rideId]. On a 409 the message is the plain copy for its code.
  /// [ScheduledResult.value] is the reserved row (null when a 2xx carried
  /// none; the lists reload either way).
  Future<ScheduledResult<ScheduledRow?>> reserve(
    String rideId, {
    DateTime? pausedUntil,
  }) async {
    http.Response res;
    try {
      res = await authedPost(
        Uri.parse(ApiConstants.driverReserveRideEndpoint(rideId)),
        timeout: const Duration(seconds: 12),
      );
    } catch (_) {
      debugPrint('[scheduled] reserve $rideId failed (network)');
      return const ScheduledResult.fail(networkMessage);
    }
    debugPrint('[scheduled] reserve $rideId -> ${res.statusCode}');
    final body = _decode(res.body);
    if (res.statusCode == 200 || res.statusCode == 201) {
      return ScheduledResult.ok(ScheduledRow.fromJson(body));
    }
    if (_routeMissing(res)) return _unavailable();
    final err = _error(body);
    if (res.statusCode == 409 || err.code != null) {
      return ScheduledResult.fail(
        messageFor(
          err.code,
          pausedUntil: err.pausedUntil ?? pausedUntil,
          serverMessage: err.message,
        ),
        code: err.code,
      );
    }
    return ScheduledResult.fail(
      res.statusCode >= 500
          ? genericReserveMessage
          : (err.message ?? genericReserveMessage),
    );
  }

  /// Releases the driver's reservation on [rideId].
  Future<ScheduledResult<ScheduledRelease>> release(String rideId) async {
    http.Response res;
    try {
      res = await authedDelete(
        Uri.parse(ApiConstants.driverReserveRideEndpoint(rideId)),
      );
    } catch (_) {
      debugPrint('[scheduled] release $rideId failed (network)');
      return const ScheduledResult.fail(networkMessage);
    }
    debugPrint('[scheduled] release $rideId -> ${res.statusCode}');
    final body = _decode(res.body);
    if (res.statusCode == 200 || res.statusCode == 204) {
      return ScheduledResult.ok(
        ScheduledRelease(strike: body is Map && body['strike'] == true),
      );
    }
    if (_routeMissing(res)) return _unavailable();
    final err = _error(body);
    return ScheduledResult.fail(
      res.statusCode >= 500
          ? genericReleaseMessage
          : (err.message ?? genericReleaseMessage),
      code: err.code,
    );
  }

  static ScheduledResult<T> _unavailable<T>() {
    ScheduledReservationsFlag.I.markUnavailable();
    return const ScheduledResult.fail(unavailableMessage, unavailable: true);
  }

  /// 405, or a 404 that isn't about one ride (FastAPI's "Not Found" for an
  /// unknown route, or the flag-off 404). "Ride not found" is per ride.
  static bool _routeMissing(http.Response res) {
    if (res.statusCode == 405) return true;
    if (res.statusCode != 404) return false;
    final body = _decode(res.body);
    final detail = body is Map ? body['detail'] : null;
    if (detail == null) return true;
    if (detail is String) {
      final d = detail.trim().toLowerCase();
      return d.isEmpty || d == 'not found';
    }
    return false;
  }

  static Object? _decode(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  /// `{code, message}` at the top level or under FastAPI's `detail`.
  static ({String? code, String? message, DateTime? pausedUntil}) _error(
    Object? body,
  ) {
    if (body is! Map) return (code: null, message: null, pausedUntil: null);
    final detail = body['detail'];
    final src = detail is Map ? detail : body;
    final code = src['code']?.toString().trim();
    final message =
        src['message']?.toString() ?? (detail is String ? detail : null);
    final paused = src['paused_until'] ?? body['paused_until'];
    return (
      code: code == null || code.isEmpty ? null : code,
      message: message,
      pausedUntil: ScheduledPickup.parse(paused),
    );
  }
}
