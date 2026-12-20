import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// The driver's dispatch choices (Phase J, API #211):
/// `GET /drivers/me/dispatch-preferences` →
/// `{accept_class_upgrades: bool, class_upgrade_fallback_enabled: bool}`.
class DispatchPreferences {
  const DispatchPreferences({
    required this.acceptClassUpgrades,
    required this.classUpgradeFallbackEnabled,
  });

  /// May this driver be offered rides booked in a smaller class their vehicle
  /// can serve. The server's default is true.
  final bool acceptClassUpgrades;

  /// Whether the upgrade fallback runs at all (`CLASS_UPGRADE_FALLBACK_ENABLED`
  /// on the server). Off: the choice is stored but changes nothing yet.
  final bool classUpgradeFallbackEnabled;

  /// Null when [json] is not the documented shape. A missing
  /// `accept_class_upgrades` reads as the server default (true); only a
  /// literal `true` turns the fallback on.
  static DispatchPreferences? fromJson(Object? json) {
    if (json is! Map) return null;
    return DispatchPreferences(
      acceptClassUpgrades: json['accept_class_upgrades'] != false,
      classUpgradeFallbackEnabled:
          json['class_upgrade_fallback_enabled'] == true,
    );
  }

  DispatchPreferences copyWith({bool? acceptClassUpgrades}) =>
      DispatchPreferences(
        acceptClassUpgrades: acceptClassUpgrades ?? this.acceptClassUpgrades,
        classUpgradeFallbackEnabled: classUpgradeFallbackEnabled,
      );
}

/// The PUT was not stored (non-2xx, unreadable body, or no connection).
class DispatchPreferencesException implements Exception {
  DispatchPreferencesException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads and writes [DispatchPreferences] with the signed-in driver's token.
class DispatchPreferencesService {
  const DispatchPreferencesService._();

  /// The driver's preferences, or null when they can't be shown: the route
  /// 404s (an API that predates it, or no driver profile), any other error,
  /// or an unreadable body. Never throws.
  static Future<DispatchPreferences?> load() async {
    try {
      final res =
          await authedGet(Uri.parse(ApiConstants.dispatchPreferencesEndpoint));
      if (res.statusCode != 200) return null;
      return DispatchPreferences.fromJson(json.decode(res.body));
    } catch (_) {
      return null;
    }
  }

  /// Stores [accept] and returns what the server now holds (null when it
  /// answered 200 with a body that can't be read: stored, but echo nothing).
  /// Throws [DispatchPreferencesException] when it was not stored.
  static Future<DispatchPreferences?> setAcceptClassUpgrades(bool accept) async {
    final http.Response res;
    try {
      res = await authedPut(
        Uri.parse(ApiConstants.dispatchPreferencesEndpoint),
        body: json.encode({'accept_class_upgrades': accept}),
      );
    } catch (_) {
      throw DispatchPreferencesException(
        'Couldn\'t reach Riden. Check your connection and try again.',
      );
    }
    if (res.statusCode != 200) {
      throw DispatchPreferencesException(
        'Your choice wasn\'t saved. Please try again.',
      );
    }
    try {
      return DispatchPreferences.fromJson(json.decode(res.body));
    } catch (_) {
      return null;
    }
  }
}
