// Holds the privacy-gated device fingerprint for the whole app.
//
// Everything is OFF unless the server says on: the controller asks the public
// GET /config/client-flags, and only when `behavioral_analytics_enabled` is
// literally `true` does it collect anything. Fail closed: an unreachable
// endpoint, a non-200, or a malformed answer all mean "off".
//
// It never blocks: [warmUp] and [refreshAfterSignIn] are fire-and-forget, and
// requests only do a synchronous read of [fingerprintOrNull] (via [attach]),
// which is null until a fingerprint exists. See device_fingerprint_service.dart
// for what is collected.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/services/device_fingerprint_service.dart';

/// Source of the server-side privacy switch.
abstract class ClientFlagsSource {
  /// Throws when the answer cannot be obtained (the caller treats that as off).
  Future<bool> behavioralAnalyticsEnabled();
}

/// GET `<base>/config/client-flags`: public, unauthenticated, cacheable. No
/// Authorization header and no user data are sent.
class HttpClientFlagsSource implements ClientFlagsSource {
  HttpClientFlagsSource(this.url, {this.timeout = const Duration(seconds: 5)});

  final String url;
  final Duration timeout;

  @override
  Future<bool> behavioralAnalyticsEnabled() async {
    final res = await http
        .get(Uri.parse(url), headers: const {'Accept': 'application/json'})
        .timeout(timeout);
    if (res.statusCode != 200) {
      throw StateError('client-flags answered ${res.statusCode}');
    }
    final body = jsonDecode(res.body);
    // Strict: only the JSON literal true turns collection on ("true", 1 and a
    // missing key are all off).
    return body is Map && body['behavioral_analytics_enabled'] == true;
  }
}

class DeviceController extends GetxController {
  DeviceController({
    ClientFlagsSource? flags,
    DeviceFingerprintCollector? collector,
    DateTime Function()? clock,
    this.flagTtl = const Duration(minutes: 10),
    this.failureRetry = const Duration(minutes: 1),
    this.recollectInterval = const Duration(minutes: 5),
  })  : _flags = flags ??
            HttpClientFlagsSource(ApiConstants.clientFlagsEndpoint),
        _collector = collector ?? DeviceFingerprintCollector(),
        _now = clock ?? DateTime.now;

  final ClientFlagsSource _flags;
  final DeviceFingerprintCollector _collector;
  final DateTime Function() _now;

  /// How long a flag answer is trusted. The server also sends a short
  /// Cache-Control, so a switch-off reaches the apps within minutes.
  final Duration flagTtl;

  /// After a failed flag fetch: stay off, and try again after this long.
  final Duration failureRetry;

  /// Minimum gap between two collections triggered by sign-ins.
  final Duration recollectInterval;

  bool _enabled = false;
  DateTime? _flagFreshUntil;
  Map<String, Object>? _fingerprint;
  DateTime? _collectedAt;
  Future<void>? _inFlight;

  /// Whether the server currently has collection switched on (as last read).
  bool get analyticsEnabled => _enabled;

  bool get _flagFresh {
    final until = _flagFreshUntil;
    return until != null && _now().isBefore(until);
  }

  /// The fingerprint to send, or null: flag off, flag answer too old (a
  /// refresh is started in the background), nothing collected yet, or the
  /// collection failed. Synchronous and cheap; safe to call on every request.
  Map<String, Object>? get fingerprintOrNull {
    if (!_enabled) return null;
    if (!_flagFresh) {
      warmUp(); // re-ask the server; until it answers, send nothing
      return null;
    }
    return _fingerprint;
  }

  /// Fire-and-forget: read the flag and, if it is on, collect. Never throws,
  /// never blocks startup.
  void warmUp() => unawaited(ensureLoaded());

  /// Called after a successful sign-in so the signals (mock location, VPN...)
  /// are fresh for the booking and payment calls that follow. Rate-limited by
  /// [recollectInterval]; never blocks.
  void refreshAfterSignIn() => unawaited(ensureLoaded(recollect: true));

  /// Brings the flag and the fingerprint up to date. One run at a time: a
  /// caller arriving during a run shares it. Never throws.
  Future<void> ensureLoaded({bool recollect = false}) {
    final running = _inFlight;
    if (running != null) return running;
    return _inFlight = _load(recollect).whenComplete(() => _inFlight = null);
  }

  Future<void> _load(bool recollect) async {
    try {
      if (!_flagFresh) await _fetchFlag();
      if (!_enabled) {
        // Off (or unknown): hold nothing.
        _fingerprint = null;
        _collectedAt = null;
        return;
      }
      final last = _collectedAt;
      final due = _fingerprint == null ||
          (recollect &&
              (last == null || _now().difference(last) >= recollectInterval));
      if (!due) return;
      _fingerprint = await _collector.collect();
      _collectedAt = _now();
    } catch (_) {
      // Anything unexpected: send nothing.
      _fingerprint = null;
    }
  }

  Future<void> _fetchFlag() async {
    try {
      _enabled = await _flags.behavioralAnalyticsEnabled();
      _flagFreshUntil = _now().add(flagTtl);
      _trace(_enabled ? 'collection on' : 'collection off');
    } catch (e) {
      _enabled = false; // fail closed
      _flagFreshUntil = _now().add(failureRetry);
      _trace('flag unavailable (${e.runtimeType}); collection off');
    }
  }

  /// Adds the fingerprint to [body] when there is one (see
  /// [mergeDeviceFingerprint]); otherwise returns [body] untouched, so the key
  /// is absent. Safe to call before the controller is registered.
  static Map<String, dynamic>? attach(Map<String, dynamic>? body) {
    if (!Get.isRegistered<DeviceController>()) return body;
    return mergeDeviceFingerprint(
        body, Get.find<DeviceController>().fingerprintOrNull);
  }

  static void _trace(String what) {
    if (kDebugMode) debugPrint('[device-fingerprint] $what');
  }
}
