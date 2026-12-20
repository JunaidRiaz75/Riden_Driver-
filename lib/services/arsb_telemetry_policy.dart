import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';

/// Whether the app may open its ARSB telemetry socket (1 Hz GPS to M-01)
/// for a ride.
///
/// The server decides: the public GET /config/client-flags carries
/// `arsb_telemetry_enabled`, true only while the API -> ARSB wiring is on
/// (API FINDINGS #16: the app used to stream on every accept while that
/// wiring was off).
///
/// Only the JSON literal `false` turns telemetry off. A missing key (a
/// server from before the flag) keeps today's behaviour, which is to stream.
/// A failed read reuses the last answer the server gave, else streams too,
/// so a flaky network never silently drops supervision the server wants.
class ArsbTelemetryPolicy {
  ArsbTelemetryPolicy._();
  static final ArsbTelemetryPolicy I = ArsbTelemetryPolicy._();

  /// The server caches the flags for 5 minutes (Cache-Control max-age=300).
  static const Duration ttl = Duration(minutes: 5);

  /// Reads the raw client-flags body. Tests swap it.
  @visibleForTesting
  static Future<Object?> Function() fetcher = _httpFetch;

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  bool? _enabled;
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

  /// Pure: the gate for a client-flags body. Only `false` turns it off.
  static bool enabledFrom(Object? body) =>
      !(body is Map && body['arsb_telemetry_enabled'] == false);

  /// True when the app should stream telemetry. Never throws. A successful
  /// answer is cached for [ttl]; a failure falls back to the last answer, or
  /// true when there never was one.
  Future<bool> enabled() {
    final until = _freshUntil;
    final cached = _enabled;
    if (cached != null && until != null && clock().isBefore(until)) {
      return Future.value(cached);
    }
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  Future<bool> _load() async {
    try {
      final value = enabledFrom(await fetcher());
      _enabled = value;
      _freshUntil = clock().add(ttl);
      return value;
    } catch (_) {
      return _enabled ?? true;
    }
  }

  @visibleForTesting
  void resetForTests() {
    _enabled = null;
    _freshUntil = null;
    _inFlight = null;
    fetcher = _httpFetch;
    clock = DateTime.now;
  }
}
