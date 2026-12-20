import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

typedef StopPost = Future<http.Response> Function(Uri url, {Object? body});

/// What the driver does at a stop.
enum StopAction {
  arrive('arrive'),
  depart('depart'),
  skip('skip');

  const StopAction(this.wire);
  final String wire;
}

enum StopProgressStatus {
  /// 2xx: [StopProgressResult.ride] is the updated ride.
  ok,

  /// 409 STOP_OUT_OF_ORDER: an earlier stop isn't done yet.
  /// [StopProgressResult.nextStopId] names the one to do first.
  outOfOrder,

  /// 409 STOP_ALREADY_REACHED (or any other 409): the stop moved on already.
  conflict,

  /// Neither the id route nor the index route exists on this server (only
  /// possible for skip, which older servers don't have).
  unsupported,

  /// Network error, timeout or any other status.
  failed,
}

class StopProgressResult {
  const StopProgressResult(
    this.status, {
    this.ride,
    this.nextStopId,
    this.message,
    this.httpStatus,
  });

  final StopProgressStatus status;
  final Map<String, dynamic>? ride;
  final String? nextStopId;

  /// The server's message for an error, when it sent a readable one.
  final String? message;
  final int? httpStatus;

  bool get ok => status == StopProgressStatus.ok;
}

/// Stop progress for the driver: arrive, depart and skip.
///
/// Uses the id routes (`/stops/by-id/{stop_id}/{action}`) when the stop has an
/// id, so a stop the rider removed meanwhile can't shift the index under the
/// driver. A 404/405 there means an older server: the index route is tried
/// instead. Never throws; logs nothing (the caller logs ids only).
class StopProgressApi {
  StopProgressApi({StopPost? post}) : _post = post ?? _authedPost;

  final StopPost _post;

  static Future<http.Response> _authedPost(Uri url, {Object? body}) =>
      authedPost(url, body: body, timeout: const Duration(seconds: 10));

  Future<StopProgressResult> send(
    String rideId,
    List<RideStopModel> stops,
    int index,
    StopAction action, {
    String? reason,
  }) async {
    if (index < 0 || index >= stops.length) {
      return const StopProgressResult(StopProgressStatus.failed);
    }
    final body = action == StopAction.skip
        ? json.encode({'reason': reason ?? ''})
        : null;
    final id = stops[index].id;
    try {
      if (id != null && id.isNotEmpty) {
        final res = await _post(
          Uri.parse(
            ApiConstants.driverStopByIdEndpoint(rideId, id, action.wire),
          ),
          body: body,
        );
        if (!_isMissingRoute(res.statusCode)) return _read(res);
      }
      final res = await _post(
        Uri.parse(_indexUrl(rideId, index, action)),
        body: body,
      );
      if (action == StopAction.skip && _isMissingRoute(res.statusCode)) {
        return StopProgressResult(
          StopProgressStatus.unsupported,
          httpStatus: res.statusCode,
        );
      }
      return _read(res);
    } catch (_) {
      return const StopProgressResult(StopProgressStatus.failed);
    }
  }

  static bool _isMissingRoute(int status) => status == 404 || status == 405;

  static String _indexUrl(
    String rideId,
    int index,
    StopAction action,
  ) => switch (action) {
    StopAction.arrive => ApiConstants.driverStopArriveEndpoint(rideId, index),
    StopAction.depart => ApiConstants.driverStopDepartEndpoint(rideId, index),
    StopAction.skip => ApiConstants.driverStopSkipEndpoint(rideId, index),
  };

  static StopProgressResult _read(http.Response res) {
    Object? decoded;
    try {
      decoded = json.decode(res.body);
    } catch (_) {}
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final ride = _rideOf(decoded);
      return StopProgressResult(
        StopProgressStatus.ok,
        ride: ride,
        httpStatus: res.statusCode,
      );
    }
    final detail = decoded is Map ? decoded['detail'] : null;
    final code = detail is Map ? detail['code']?.toString() : null;
    final message = detail is Map
        ? detail['message']?.toString()
        : (detail is String ? detail : null);
    if (res.statusCode == 409) {
      if (code == 'STOP_OUT_OF_ORDER') {
        final next =
            (detail is Map ? detail['next_stop_id'] : null) ??
            (decoded is Map ? decoded['next_stop_id'] : null);
        return StopProgressResult(
          StopProgressStatus.outOfOrder,
          nextStopId: next?.toString(),
          message: message,
          httpStatus: 409,
        );
      }
      return StopProgressResult(
        StopProgressStatus.conflict,
        message: message,
        httpStatus: 409,
      );
    }
    return StopProgressResult(
      StopProgressStatus.failed,
      message: message,
      httpStatus: res.statusCode,
    );
  }

  /// The ride in a write response: the body itself (`RideResponse`), or a
  /// `ride` object inside it.
  static Map<String, dynamic>? _rideOf(Object? decoded) {
    if (decoded is! Map) return null;
    final inner = decoded['ride'];
    if (inner is Map && decoded['id'] == null && decoded['_id'] == null) {
      return Map<String, dynamic>.from(inner);
    }
    return Map<String, dynamic>.from(decoded);
  }

  /// "Stop 2 · 12 Main St" for the stop with [stopId], else null.
  static String? describeStop(List<RideStopModel> stops, String? stopId) {
    if (stopId == null) return null;
    final i = stops.indexWhere((s) => s.id == stopId);
    if (i < 0) return null;
    final address = stops[i].address.split(',').first.trim();
    return address.isEmpty ? 'Stop ${i + 1}' : 'Stop ${i + 1} · $address';
  }
}
