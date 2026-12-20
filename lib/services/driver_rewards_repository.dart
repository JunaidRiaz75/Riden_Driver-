import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/driver_rewards.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/single_flight.dart';

typedef RewardsGet = Future<http.Response> Function(Uri url);
typedef RewardsPost = Future<http.Response> Function(Uri url, String body);

Future<http.Response> _authedGet(Uri url) => authedGet(url);
Future<http.Response> _authedPost(Uri url, String body) =>
    authedPost(url, body: body);

/// What POST /drivers/referral/claim came back with.
class ReferralClaimResult {
  const ReferralClaimResult.ok() : ok = true, code = null, message = null;
  const ReferralClaimResult.fail(this.message, {this.code}) : ok = false;

  final bool ok;

  /// REFERRAL_INVALID | REFERRAL_SELF | REFERRAL_TOO_LATE |
  /// REFERRAL_ALREADY_SET | REFERRAL_OFF (null for network/other failures).
  final String? code;

  /// Words for the driver: the server's message, else our copy for [code].
  final String? message;
}

/// GET /drivers/rewards and POST /drivers/referral/claim.
///
/// [fetch] never throws. Both parts are extras on the Home Options sheet, so
/// an older server (404), a part switched off (null) and a failed request all
/// leave the sheet as it always was. A failure keeps what was last shown.
/// [current] is what the sheet's card and row listen to; logs carry status
/// codes only.
class DriverRewardsRepository {
  DriverRewardsRepository({
    RewardsGet? get,
    RewardsPost? post,
    this.ttl = const Duration(minutes: 1),
    DateTime Function()? clock,
  }) : _get = get ?? _authedGet,
       _post = post ?? _authedPost,
       _now = clock ?? DateTime.now;

  static DriverRewardsRepository I = DriverRewardsRepository();

  /// Bumped by a rewards push: an open screen or sheet re-reads.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  final RewardsGet _get;
  final RewardsPost _post;
  final Duration ttl;
  final DateTime Function() _now;
  final SingleFlight<DriverRewards?> _flight = SingleFlight();

  /// The last answer (null: nothing to show).
  final ValueNotifier<DriverRewards?> current = ValueNotifier(null);
  DateTime? _at;

  static const String networkMessage =
      "Couldn't reach Riden. Check your connection and try again.";
  static const String genericClaimMessage =
      "Couldn't add that code. Try again.";

  /// Our copy for a claim error code (used when the server sends no message).
  static String messageFor(String? code) {
    switch (code) {
      case 'REFERRAL_INVALID':
        return "That code isn't valid. Check it and try again.";
      case 'REFERRAL_SELF':
        return "You can't use your own referral code.";
      case 'REFERRAL_TOO_LATE':
        return 'Referral codes can only be added soon after signing up, '
            'before your first completed ride.';
      case 'REFERRAL_ALREADY_SET':
        return "You've already added a referral code.";
      case 'REFERRAL_OFF':
        return "Referrals aren't available in your city right now.";
    }
    return genericClaimMessage;
  }

  /// Forget the driver's rewards (sign-out, tests).
  void reset() {
    current.value = null;
    _at = null;
  }

  Future<DriverRewards?> fetch({bool force = false}) {
    final at = _at;
    if (!force && at != null && _now().difference(at) < ttl) {
      return Future.value(current.value);
    }
    return _flight.run(_load);
  }

  Future<DriverRewards?> _load() async {
    try {
      final res = await _get(Uri.parse(ApiConstants.driverRewardsEndpoint));
      if (res.statusCode == 404 || res.statusCode == 405) {
        return _remember(null); // older server / program off
      }
      if (res.statusCode != 200) {
        debugPrint('[rewards] GET -> ${res.statusCode}');
        return current.value;
      }
      final rewards = DriverRewards.fromJson(jsonDecode(res.body));
      return _remember(rewards.isEmpty ? null : rewards);
    } catch (_) {
      return current.value;
    }
  }

  DriverRewards? _remember(DriverRewards? value) {
    current.value = value;
    _at = _now();
    return value;
  }

  /// Adds someone else's referral code to this driver's account. On success
  /// the rewards are re-read.
  Future<ReferralClaimResult> claim(String code) async {
    final clean = code.trim().toUpperCase();
    if (clean.isEmpty) {
      return ReferralClaimResult.fail(
        messageFor('REFERRAL_INVALID'),
        code: 'REFERRAL_INVALID',
      );
    }
    http.Response res;
    try {
      res = await _post(
        Uri.parse(ApiConstants.driverReferralClaimEndpoint),
        jsonEncode({'code': clean}),
      );
    } catch (_) {
      return const ReferralClaimResult.fail(networkMessage);
    }
    debugPrint('[rewards] claim -> ${res.statusCode}');
    if (res.statusCode == 200 || res.statusCode == 201) {
      unawaited(fetch(force: true));
      return const ReferralClaimResult.ok();
    }
    final err = _error(res.body);
    if (err.code == null && (res.statusCode == 404 || res.statusCode == 405)) {
      return ReferralClaimResult.fail(
        messageFor('REFERRAL_OFF'),
        code: 'REFERRAL_OFF',
      );
    }
    final server = err.message?.trim() ?? '';
    return ReferralClaimResult.fail(
      server.isNotEmpty && res.statusCode < 500 ? server : messageFor(err.code),
      code: err.code,
    );
  }

  /// `{code, message}` under FastAPI's `detail`, or at the top level.
  static ({String? code, String? message}) _error(String body) {
    Object? json;
    try {
      json = jsonDecode(body);
    } catch (_) {
      return (code: null, message: null);
    }
    if (json is! Map) return (code: null, message: null);
    final detail = json['detail'];
    final src = detail is Map ? detail : json;
    final code = (src['code'] ?? src['error_code'])?.toString().trim();
    final message =
        src['message']?.toString() ?? (detail is String ? detail : null);
    return (code: code == null || code.isEmpty ? null : code, message: message);
  }
}
