import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keychain / Keystore storage for the session secrets that used to live in
/// SharedPreferences as plain text: the access token and the refresh token.
///
/// Reads migrate on first use — a value still sitting under the old
/// SharedPreferences key is moved into secure storage and the plain copy is
/// deleted. Secrets are never written to SharedPreferences: if the secure
/// store is unavailable (a broken keystore, unit tests without the keychain
/// fake) the value is simply not persisted, so the session lasts until the
/// app restarts and the driver signs in again.
class SessionSecrets {
  SessionSecrets._();

  static const String refreshToken = 'refresh_token';

  /// The short-lived access token (same key the plain copy used).
  static const String accessToken = 'auth_token';
  static const String phoneRecoveryToken = 'phone_recovery_token';

  /// Left behind by builds that kept the driver's password for a "silent
  /// re-login". Never written any more; [purgeSavedCredentials] deletes them.
  @visibleForTesting
  static const String legacySavedPassword = 'saved_password';
  @visibleForTesting
  static const String legacySavedIdentifier = 'saved_identifier';

  static const List<String> _keys = [
    refreshToken,
    accessToken,
    phoneRecoveryToken,
    legacySavedPassword,
    legacySavedIdentifier,
  ];

  /// Tests may swap the backing store.
  @visibleForTesting
  static FlutterSecureStorage storage = const FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static Future<String> read(String key) async {
    String? secure;
    var secureOk = true;
    try {
      secure = await storage.read(key: key);
    } catch (e) {
      secureOk = false;
      if (kDebugMode) {
        debugPrint('SessionSecrets: secure read unavailable ($key)');
      }
    }
    if (secure != null && secure.isNotEmpty) return secure;

    // Migrate a value left behind by an earlier build: move it, then drop
    // the plain copy. If the secure store is down the old copy is still
    // used (never re-written) until a later read can move it.
    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getString(key) ?? '';
    if (legacy.isNotEmpty && secureOk) {
      try {
        await storage.write(key: key, value: legacy);
        await prefs.remove(key);
      } catch (_) {
        // Keep the plain copy until the secure write works.
      }
    }
    return legacy;
  }

  /// Stores [value] in the keychain/keystore only. A stale plain copy is
  /// always removed first, so it can never shadow the new value.
  static Future<void> write(String key, String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {}
    try {
      await storage.write(key: key, value: value);
    } catch (_) {
      // Not persisted: the session won't survive a restart.
      if (kDebugMode) {
        debugPrint('SessionSecrets: secure write unavailable ($key)');
      }
    }
  }

  static Future<void> delete(String key) async {
    try {
      await storage.delete(key: key);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {}
  }

  /// One-time clean-up on app start: earlier builds saved the driver's
  /// password (and sign-in identifier) for a silent re-login. Deletes both
  /// from secure storage and from SharedPreferences. Never throws.
  static Future<void> purgeSavedCredentials() async {
    await delete(legacySavedPassword);
    await delete(legacySavedIdentifier);
  }

  /// Drops every session secret, from both stores. Never throws.
  static Future<void> clear() async {
    for (final k in _keys) {
      await delete(k);
    }
  }
}
