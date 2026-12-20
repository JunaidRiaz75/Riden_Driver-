import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// How a verification attempt ended.
enum RiskVerifyOutcome {
  /// The code was right (or the server already holds it verified).
  verified,

  /// The server rejected the code.
  incorrect,

  /// The attempt could not be judged (offline, a server error, an endpoint
  /// that is not there): the driver may simply try again, and it does not use
  /// up one of their attempts.
  unavailable,

  /// The server says no attempts are left (`locked: true`).
  locked,

  /// The challenge expired on the server (410).
  expired,
}

/// An outcome plus what the server said about the attempts left.
class RiskVerifyResult {
  const RiskVerifyResult(this.outcome, {this.attemptsRemaining});

  final RiskVerifyOutcome outcome;

  /// The server's count of guesses left, when it sent one.
  final int? attemptsRemaining;
}

/// Verifies the code a driver typed on the risk challenge.
///
/// `POST /driver-rides/{ride_id}/risk-challenge/verify` (an alias of
/// `/bookings/{id}/verify-challenge`, app/api/risk_challenge_routes.py).
abstract class RiskChallengeRepository {
  Future<RiskVerifyOutcome> verify({
    required String rideId,
    required String code,
  });
}

/// A repository that also passes on the server's attempt count; the
/// controller prefers it, so the server — not the app — counts attempts.
abstract class DetailedRiskChallengeRepository implements RiskChallengeRepository {
  Future<RiskVerifyResult> verifyDetailed({
    required String rideId,
    required String code,
  });
}

typedef RiskPost = Future<http.Response> Function(Uri url, Object body);

Future<http.Response> _authedSend(Uri url, Object body) =>
    authedPost(url, body: body);

/// `POST /driver-rides/{ride_id}/risk-challenge/verify` with `{"code": "1234"}`
/// (app/services/risk_challenge_service.py):
///  * 200 `{"verified": true}` (or an empty 200) -> verified;
///  * 200 `{"locked": true}` -> locked;
///  * 200 `{"verified": false, "attempts_remaining": n}`, 400, 403, 422 ->
///    incorrect (n passed on);
///  * 410 "already verified" (the first answer was lost) -> verified;
///  * 410 "expired" -> expired;
///  * anything else (404, 409, 5xx), or an error -> unavailable.
class HttpRiskChallengeRepository implements DetailedRiskChallengeRepository {
  HttpRiskChallengeRepository({RiskPost? post}) : _post = post ?? _authedSend;

  final RiskPost _post;

  static Uri endpoint(String rideId) => Uri.parse(
    '${ApiConstants.baseUrl.replaceAll('/auth', '')}/driver-rides/$rideId/risk-challenge/verify',
  );

  @override
  Future<RiskVerifyOutcome> verify({
    required String rideId,
    required String code,
  }) async =>
      (await verifyDetailed(rideId: rideId, code: code)).outcome;

  @override
  Future<RiskVerifyResult> verifyDetailed({
    required String rideId,
    required String code,
  }) async {
    try {
      final res = await _post(endpoint(rideId), jsonEncode({'code': code}));
      switch (res.statusCode) {
        case 200:
          return _from200(res.body);
        case 400:
        case 403:
        case 422:
          return const RiskVerifyResult(RiskVerifyOutcome.incorrect);
        case 410:
          return RiskVerifyResult(_detail(res.body).contains('verified')
              ? RiskVerifyOutcome.verified
              : RiskVerifyOutcome.expired);
        default:
          return const RiskVerifyResult(RiskVerifyOutcome.unavailable);
      }
    } catch (_) {
      return const RiskVerifyResult(RiskVerifyOutcome.unavailable);
    }
  }

  static RiskVerifyResult _from200(String body) {
    if (body.trim().isEmpty) return const RiskVerifyResult(RiskVerifyOutcome.verified);
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      // an unreadable 200 body: the status code is all we have
      return const RiskVerifyResult(RiskVerifyOutcome.verified);
    }
    if (decoded is! Map || !decoded.containsKey('verified')) {
      return const RiskVerifyResult(RiskVerifyOutcome.verified);
    }
    if (decoded['verified'] == true) {
      return const RiskVerifyResult(RiskVerifyOutcome.verified);
    }
    final left = decoded['attempts_remaining'];
    final remaining = left is num ? left.toInt() : null;
    if (decoded['locked'] == true) {
      return const RiskVerifyResult(RiskVerifyOutcome.locked, attemptsRemaining: 0);
    }
    return RiskVerifyResult(RiskVerifyOutcome.incorrect, attemptsRemaining: remaining);
  }

  static String _detail(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) return (decoded['detail'] ?? '').toString().toLowerCase();
    } catch (_) {}
    return '';
  }
}
