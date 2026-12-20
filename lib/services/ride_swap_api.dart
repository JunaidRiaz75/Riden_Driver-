import 'dart:convert';

import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/ride_swap.dart';
import 'package:riden_driver_app/utils/api_error.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// How a swap call ended.
enum SwapCallKind {
  /// 2xx: [SwapCallResult.body] is the ride.
  ok,

  /// 409 SWAP_OFFER_EXPIRED: the offer window closed first.
  expired,

  /// 429 PIN_ATTEMPTS: too many wrong PINs on this ride (by code only).
  attempts,

  /// 409 RIDE_STATE_CHANGED: a ride moved while the call ran.
  stateChanged,

  /// 429 SWAP_LIMIT: swaps are paused on this account.
  limit,

  /// Any other refusal (the ride is gone, the flag is off, ...).
  refused,

  /// No answer at all.
  network,
}

class SwapCallResult {
  const SwapCallResult(this.kind, {this.message = '', this.body = ''});

  final SwapCallKind kind;

  /// The driver-facing text of a refusal.
  final String message;

  /// The raw response body.
  final String body;

  bool get isOk => kind == SwapCallKind.ok;

  static SwapCallResult fromResponse(int status, String body) {
    if (status == 200 || status == 201) {
      return SwapCallResult(SwapCallKind.ok, body: body);
    }
    final err = ApiError.rideAction(body, 'Server error: $status');
    SwapCallKind kind = SwapCallKind.refused;
    if (err.isRideStateChanged) kind = SwapCallKind.stateChanged;
    if (err.code == swapOfferExpiredCode) kind = SwapCallKind.expired;
    if (err.code == pinAttemptsCode) kind = SwapCallKind.attempts;
    if (err.code == swapLimitCode) kind = SwapCallKind.limit;
    return SwapCallResult(
      kind,
      message: kind == SwapCallKind.limit ? swapLimitMessage : err.message,
      body: body,
    );
  }
}

/// The wrong-car swap calls (API `RIDE_SWAP_ENABLED`). None is ever queued
/// for later: each needs the server's answer right now.
class RideSwapApi {
  const RideSwapApi._();

  static const Duration _timeout = Duration(seconds: 10);

  /// POST /driver-rides/{rideId}/swap/confirm {"ride_id", "pin"}: take the
  /// other rider's trip. Success is the started ride.
  static Future<SwapCallResult> confirm(
    String rideId,
    String swapRideId,
    String pin,
  ) => _post(
    ApiConstants.swapConfirmEndpoint(rideId),
    json.encode({'ride_id': swapRideId, 'pin': pin}),
  );

  /// POST /driver-rides/{rideId}/swap/accept: take the offered rider.
  static Future<SwapCallResult> accept(String rideId) =>
      _post(ApiConstants.swapAcceptEndpoint(rideId));

  /// POST /driver-rides/{rideId}/swap/decline. Best effort.
  static Future<void> decline(String rideId) async {
    await _post(ApiConstants.swapDeclineEndpoint(rideId));
  }

  /// GET /driver-rides/swap-offer: the offer waiting for this driver, or null
  /// (`{"offer": null}`, an older API's 404, any error, an unreadable body).
  /// Never throws.
  static Future<SwapOffer?> pendingOffer() async {
    try {
      final res = await authedGet(
        Uri.parse(ApiConstants.swapOfferEndpoint),
        timeout: _timeout,
      );
      if (res.statusCode != 200) return null;
      return parseOffer(res.body);
    } catch (_) {
      return null;
    }
  }

  /// The offer in a `{"offer": {...} | null}` body; null for anything else.
  static SwapOffer? parseOffer(String body, {DateTime? now}) {
    try {
      final data = json.decode(body);
      final offer = data is Map ? data['offer'] : null;
      return offer is Map ? SwapOffer.tryParse(offer, now: now) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<SwapCallResult> _post(String url, [String? body]) async {
    try {
      final res = await authedPost(
        Uri.parse(url),
        body: body,
        timeout: _timeout,
      );
      return SwapCallResult.fromResponse(res.statusCode, res.body);
    } catch (_) {
      return const SwapCallResult(
        SwapCallKind.network,
        message: 'Connection error. Please try again.',
      );
    }
  }
}
