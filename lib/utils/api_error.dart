import 'dart:convert';

/// The machine code the API puts on a lost ride-status race (K0-3): accept,
/// arrive, start, complete, end early, driver cancel and no-show answer
/// 409 `{"detail": {"code": "RIDE_STATE_CHANGED", "message": ...}}` when the
/// ride moved (e.g. the passenger cancelled) between the server's read and
/// its write.
const String rideStateChangedCode = 'RIDE_STATE_CHANGED';

/// Start on a PIN ride that has no stored PIN (the rider has to make a new
/// one): 403 `{"detail": {"code": "PIN_MISSING_REGENERATE", ...}}`.
const String pinMissingCode = 'PIN_MISSING_REGENERATE';

/// Start with no PIN while the driver is far from the pickup: 403
/// `{"detail": {"code": "PIN_REQUIRED_FAR_FROM_PICKUP", "message": ...}}`.
/// The PIN dialog opens showing the server's message.
const String pinRequiredFarCode = 'PIN_REQUIRED_FAR_FROM_PICKUP';

/// Too many wrong PINs on one ride: 429 with code `PIN_ATTEMPTS` (what the
/// API sends, also used by ride swaps) or `PIN_LOCKED`, plus a message. The
/// ride stays locked until the rider makes a New PIN.
const String pinLockedCode = 'PIN_LOCKED';

/// What the driver is told on [pinLockedCode] when the server sends no
/// message of its own.
const String pinLockedMessage =
    'Too many wrong PINs. Ask the rider to tap New PIN in their app, then '
    'enter the new code.';

/// What the driver is told on [rideStateChangedCode]. The app re-reads the
/// ride straight away, so this says so instead of the server's "refresh and
/// try again".
const String rideStateChangedMessage = 'This ride just changed — refreshing.';

/// A failed API call's body, reduced to what the app needs: the machine
/// [code] (from a `{code, message}` detail, '' otherwise) and a
/// driver-facing [message].
class ApiError {
  const ApiError(this.code, this.message);

  final String code;
  final String message;

  bool get isRideStateChanged => code == rideStateChangedCode;

  /// Reads a FastAPI error body. `detail` may be a plain string (older
  /// routes), a `{code, message}` map, or a 422 validation list (first
  /// `msg`, without pydantic's "Value error, " prefix); a top-level
  /// `message` is used when there is no `detail`. Never shows a raw map or
  /// list: anything unreadable gives [fallback].
  factory ApiError.fromBody(String body, String fallback) {
    Object? data;
    try {
      data = json.decode(body);
    } catch (_) {
      return ApiError('', fallback);
    }
    if (data is! Map) return ApiError('', fallback);
    final d = data['detail'] ?? data['message'];
    if (d is String) {
      final s = d.trim();
      return ApiError('', s.isEmpty ? fallback : s);
    }
    if (d is Map) {
      final code = d['code']?.toString() ?? '';
      final m = d['message']?.toString().trim() ?? '';
      return ApiError(code, m.isEmpty ? fallback : m);
    }
    if (d is List && d.isNotEmpty && d.first is Map) {
      final msg = (d.first as Map)['msg']?.toString().trim() ?? '';
      if (msg.isNotEmpty) {
        return ApiError('', msg.replaceFirst('Value error, ', ''));
      }
    }
    return ApiError('', fallback);
  }

  /// Like [ApiError.fromBody], but a lost ride race reads as
  /// [rideStateChangedMessage]. Use for ride-action errors.
  factory ApiError.rideAction(String body, String fallback) {
    final e = ApiError.fromBody(body, fallback);
    return e.isRideStateChanged
        ? const ApiError(rideStateChangedCode, rideStateChangedMessage)
        : e;
  }

  @override
  String toString() => 'ApiError($code: $message)';
}

/// The driver-facing text of an error body (see [ApiError.fromBody]).
String apiErrorMessage(String body, String fallback) =>
    ApiError.fromBody(body, fallback).message;

/// The `detail.code` of an error body, or ''.
String apiErrorCode(String body) => ApiError.fromBody(body, '').code;
