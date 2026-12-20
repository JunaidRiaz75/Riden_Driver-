import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riden_driver_app/utils/debug_log.dart';

/// Sign in with Apple: revoke the user's Apple tokens before the account is
/// deleted (App Store Guideline 5.1.1(v)), client side through Firebase.
///
/// Firebase needs a fresh Apple authorization code for that, so the Apple
/// sheet is shown once more (re-authentication). Best effort: a cancelled
/// sheet, a non-Apple account or any error never stops the deletion.
class AppleTokenRevoke {
  AppleTokenRevoke._();

  /// Whether the signed-in Firebase user has an Apple identity. Tests swap it.
  @visibleForTesting
  static bool Function() isAppleUser = _defaultIsAppleUser;

  /// Re-authenticates with Apple and returns the fresh authorization code
  /// (null when none came back). Tests swap it.
  @visibleForTesting
  static Future<String?> Function() freshCode = _defaultFreshCode;

  /// Revokes with the code. Tests swap it.
  @visibleForTesting
  static Future<void> Function(String code) revoke =
      (code) => FirebaseAuth.instance.revokeTokenWithAuthorizationCode(code);

  /// Returns whether Apple accepted the revocation. Never throws.
  static Future<bool> beforeDeletion() async {
    try {
      if (!isAppleUser()) return false;
      final code = await freshCode();
      if (code == null || code.isEmpty) return false;
      await revoke(code);
      return true;
    } catch (e) {
      // ignore: avoid_print
      debugLog('apple.revoke skipped: ${e.runtimeType}');
      return false;
    }
  }

  static bool _defaultIsAppleUser() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    return user.providerData.any((p) => p.providerId == 'apple.com');
  }

  static Future<String?> _defaultFreshCode() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    final cred = await user.reauthenticateWithProvider(AppleAuthProvider());
    return cred.additionalUserInfo?.authorizationCode;
  }

  @visibleForTesting
  static void resetForTest() {
    isAppleUser = _defaultIsAppleUser;
    freshCode = _defaultFreshCode;
    revoke = (code) => FirebaseAuth.instance.revokeTokenWithAuthorizationCode(code);
  }
}
