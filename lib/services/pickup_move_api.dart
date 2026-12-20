import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/pickup_move.dart';
import 'package:riden_driver_app/utils/api_error.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

typedef PickupMoveGetter = Future<http.Response> Function(Uri url);
typedef PickupMovePoster =
    Future<http.Response> Function(Uri url, {Object? body});

/// The answer to "Send" (POST /driver-rides/{id}/pickup-move).
enum PickupMoveSendStatus {
  sent,

  /// 422 PICKUP_MOVE_TOO_FAR: more than 150 m from the current pickup.
  tooFar,

  /// 409 PICKUP_MOVE_PENDING: a request is already waiting for the rider.
  pending,

  /// 429 PICKUP_MOVE_LIMIT: three requests on this ride already.
  limit,

  /// 404: an older server (or not this driver's ride any more).
  notSupported,
  failed,
}

class PickupMoveSendResult {
  const PickupMoveSendResult(this.status, {this.request, this.message = ''});

  final PickupMoveSendStatus status;

  /// The stored request (201).
  final PickupMoveRequest? request;

  /// What to tell the driver when it was not sent.
  final String message;
}

/// GET …/pickup-move/suggest: the suggestion, or [notSupported] on a 404.
class PickupMoveSuggestResult {
  const PickupMoveSuggestResult({this.suggestion, this.notSupported = false});
  final PickupMoveSuggestion? suggestion;
  final bool notSupported;
}

/// The two driver calls of Part D. Requests go through [authedGet] /
/// [authedPost] (token refresh on 401); tests swap [get] / [post].
class PickupMoveApi {
  PickupMoveApi({this.get, this.post});

  PickupMoveGetter? get;
  PickupMovePoster? post;

  static const Duration _timeout = Duration(seconds: 8);

  Future<PickupMoveSuggestResult> suggest(String rideId) async {
    try {
      final send = get ?? (Uri u) => authedGet(u, timeout: _timeout);
      final res = await send(
        Uri.parse(ApiConstants.driverPickupMoveSuggestEndpoint(rideId)),
      );
      if (res.statusCode == 404) {
        return const PickupMoveSuggestResult(notSupported: true);
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return const PickupMoveSuggestResult();
      }
      final body = jsonDecode(res.body);
      if (body is! Map) return const PickupMoveSuggestResult();
      return PickupMoveSuggestResult(
        suggestion: PickupMoveSuggestion.fromJson(body),
      );
    } catch (e) {
      debugPrint('[PickupMove] suggest failed (${e.runtimeType})');
      return const PickupMoveSuggestResult();
    }
  }

  Future<PickupMoveSendResult> send(String rideId, PickupMoveDraft d) async {
    http.Response res;
    try {
      final p =
          post ??
          (Uri u, {Object? body}) =>
              authedPost(u, body: body, timeout: _timeout);
      res = await p(
        Uri.parse(ApiConstants.driverPickupMoveEndpoint(rideId)),
        body: jsonEncode(d.toJson()),
      );
    } catch (e) {
      debugPrint('[PickupMove] send failed (${e.runtimeType})');
      return const PickupMoveSendResult(
        PickupMoveSendStatus.failed,
        message: "Couldn't reach the server. Try again.",
      );
    }
    return parseSend(res.statusCode, res.body);
  }

  /// Pure: the result for a response.
  static PickupMoveSendResult parseSend(int status, String body) {
    if (status >= 200 && status < 300) {
      Object? decoded;
      try {
        decoded = jsonDecode(body);
      } catch (_) {}
      final raw = decoded is Map && decoded['request'] is Map
          ? decoded['request']
          : decoded;
      return PickupMoveSendResult(
        PickupMoveSendStatus.sent,
        request: PickupMoveRequest.tryParse(raw),
      );
    }
    if (status == 404) {
      return const PickupMoveSendResult(
        PickupMoveSendStatus.notSupported,
        message: "Asking the rider to move isn't available for this ride.",
      );
    }
    final err = ApiError.fromBody(body, '');
    // `detail: {code, message}`; a bare `detail: "PICKUP_MOVE_…"` too.
    final code = (err.code.isEmpty ? err.message : err.code).toUpperCase();
    if (code == 'PICKUP_MOVE_TOO_FAR') {
      return PickupMoveSendResult(
        PickupMoveSendStatus.tooFar,
        message:
            'Pick a spot within ${PickupMoveRules.maxDistanceM.round()} m '
            'of the pickup.',
      );
    }
    if (code == 'PICKUP_MOVE_PENDING') {
      return const PickupMoveSendResult(
        PickupMoveSendStatus.pending,
        message: 'You already asked. Wait for the rider to answer.',
      );
    }
    if (code == 'PICKUP_MOVE_LIMIT' || status == 429) {
      return const PickupMoveSendResult(
        PickupMoveSendStatus.limit,
        message: "You've already asked this rider 3 times.",
      );
    }
    return PickupMoveSendResult(
      PickupMoveSendStatus.failed,
      // A bare unknown code ("SOME_CODE") is not words for the driver.
      message: err.message.isEmpty || (err.code.isEmpty && code == err.message)
          ? "Couldn't send (HTTP $status). Try again."
          : err.message,
    );
  }
}
