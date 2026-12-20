import 'dart:convert';

import 'package:riden_driver_app/services/country_service.dart';

/// Mandatory mobile-number verification (owner request 2026-12-05): every
/// driver, however they signed up (Google, Apple, email/password), must have
/// a mobile number verified by SMS. The server says who still needs it
/// (`needs_phone_verification` on token responses and GET /users/me) and,
/// with its switch on, refuses driver endpoints with
/// 403 `{"detail": {"code": "PHONE_NOT_VERIFIED"}}`.
///
/// Pure helpers plus the app-wide "the server asked" hook; the screen is
/// PhoneVerifyGateScreen.
class PhoneVerification {
  PhoneVerification._();

  /// The 403 `detail.code` a driver endpoint answers with.
  static const notVerifiedCode = 'PHONE_NOT_VERIFIED';

  /// E.164: a plus, a non-zero first digit, 8 to 15 digits in all.
  static final _e164 = RegExp(r'^\+[1-9]\d{7,14}$');

  static bool isValidE164(String value) => _e164.hasMatch(value);

  /// The dial code plus the typed national number (spaces, dashes and a
  /// leading trunk 0 dropped), or null when that isn't a valid E.164 number.
  static String? toE164(Country country, String national) {
    final digits = national.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    final e164 = country.toE164(digits);
    return isValidE164(e164) ? e164 : null;
  }

  /// `needs_phone_verification` on a token response. Missing (an older
  /// server) means no: the app keeps working against it.
  static bool needsFromAuth(Map? data) =>
      data != null && data['needs_phone_verification'] == true;

  /// `needs_phone_verification` on GET /users/me (the user object or the
  /// top level). Null when the server didn't send it, so the stored flag is
  /// left alone.
  static bool? needsFromProfile(Map? user, [Map? body]) {
    for (final m in [user, body]) {
      if (m == null || !m.containsKey('needs_phone_verification')) continue;
      return m['needs_phone_verification'] == true;
    }
    return null;
  }

  /// `detail.code` of an error body, else null.
  static String? errorCode(String body) {
    try {
      final decoded = jsonDecode(body);
      final detail = decoded is Map ? decoded['detail'] : null;
      final code = detail is Map ? detail['code'] : null;
      return code?.toString();
    } catch (_) {
      return null;
    }
  }

  /// A driver endpoint refused because the phone isn't verified.
  static bool isRequired(int statusCode, String body) =>
      statusCode == 403 && errorCode(body) == notVerifiedCode;

  /// Opens the verify screen; set at startup (main.dart) to
  /// `openPhoneVerifyGate`. A seam for tests.
  static void Function()? onRequired;

  /// Calls [onRequired] when [statusCode]/[body] is the PHONE_NOT_VERIFIED
  /// refusal. Returns whether it was. Never throws.
  static bool report(int statusCode, String body) {
    if (!isRequired(statusCode, body)) return false;
    try {
      onRequired?.call();
    } catch (_) {}
    return true;
  }
}
