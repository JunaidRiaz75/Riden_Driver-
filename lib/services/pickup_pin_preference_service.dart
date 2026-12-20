import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// The PUT was not stored (non-2xx or no connection).
class PickupPinPreferenceException implements Exception {
  PickupPinPreferenceException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The driver's "ask riders for a pickup PIN" choice:
/// `GET/PUT /drivers/me/pickup-pin` ↔ `{"enabled": bool}`. It only affects
/// rides assigned after the change.
class PickupPinPreferenceService {
  const PickupPinPreferenceService._();

  /// The stored choice, or null when it can't be shown: the route 404s (an
  /// API that predates it), any other error, or an unreadable body.
  /// Never throws.
  static Future<bool?> load() async {
    try {
      final res =
          await authedGet(Uri.parse(ApiConstants.pickupPinPreferenceEndpoint));
      if (res.statusCode != 200) return null;
      return _enabled(json.decode(res.body));
    } catch (_) {
      return null;
    }
  }

  /// Stores [enabled] and returns what the server now holds (falling back to
  /// [enabled] when it answers 200 with a body that can't be read). Throws
  /// [PickupPinPreferenceException] when it was not stored.
  static Future<bool> set(bool enabled) async {
    final http.Response res;
    try {
      res = await authedPut(
        Uri.parse(ApiConstants.pickupPinPreferenceEndpoint),
        body: json.encode({'enabled': enabled}),
      );
    } catch (_) {
      throw PickupPinPreferenceException(
        'Couldn\'t reach Riden. Check your connection and try again.',
      );
    }
    if (res.statusCode != 200) {
      throw PickupPinPreferenceException(
        'Your choice wasn\'t saved. Please try again.',
      );
    }
    try {
      return _enabled(json.decode(res.body)) ?? enabled;
    } catch (_) {
      return enabled;
    }
  }

  static bool? _enabled(Object? body) =>
      body is Map && body['enabled'] is bool ? body['enabled'] as bool : null;
}
