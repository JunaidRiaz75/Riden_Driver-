import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';

/// Whether Go Online must wait for a verified email.
///
/// The server decides: the public GET /config/client-flags carries
/// `driver_email_required_to_go_online`. POST /driver-rides/presence/online
/// has had no email check since API 38c1f909, so the app blocking on email
/// was a client-only rule the server no longer has.
///
/// Only the JSON literal `true` turns the gate on. False, a missing key (an
/// API from before the flag), a non-200, a timeout or a malformed body all
/// mean "not required": the server is the authority, and none of those
/// answers says it requires an email — blocking anyway would strand drivers
/// the server would let online. If the server ever re-adds the check, it
/// sets the flag to true and refuses the go-online call itself.
class GoOnlineEmailPolicy {
  GoOnlineEmailPolicy._();
  static final GoOnlineEmailPolicy I = GoOnlineEmailPolicy._();

  /// The server caches the flags for 5 minutes (Cache-Control max-age=300).
  static const Duration ttl = Duration(minutes: 5);

  /// Reads the raw client-flags body. Tests swap it.
  @visibleForTesting
  static Future<Object?> Function() fetcher = _httpFetch;

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  bool? _required;
  DateTime? _freshUntil;
  Future<bool>? _inFlight;

  static Future<Object?> _httpFetch() async {
    final res = await http
        .get(
          Uri.parse(ApiConstants.clientFlagsEndpoint),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) {
      throw StateError('client-flags answered ${res.statusCode}');
    }
    return jsonDecode(res.body);
  }

  /// Pure: the gate value for a client-flags body.
  static bool requiredFrom(Object? body) =>
      body is Map && body['driver_email_required_to_go_online'] == true;

  /// True only when the server says Go Online needs a verified email.
  /// Never throws. A successful answer is cached for [ttl]; a failure is
  /// not cached (the next tap asks again) and reads as "not required".
  Future<bool> emailRequired() {
    final until = _freshUntil;
    final cached = _required;
    if (cached != null && until != null && clock().isBefore(until)) {
      return Future.value(cached);
    }
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  Future<bool> _load() async {
    try {
      final value = requiredFrom(await fetcher());
      _required = value;
      _freshUntil = clock().add(ttl);
      return value;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  void resetForTests() {
    _required = null;
    _freshUntil = null;
    _inFlight = null;
    fetcher = _httpFetch;
    clock = DateTime.now;
  }
}
