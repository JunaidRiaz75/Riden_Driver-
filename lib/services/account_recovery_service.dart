import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';

/// A plain ok/message result for calls that hand back nothing else.
class RecoveryResult {
  const RecoveryResult({required this.ok, this.message});
  final bool ok;
  final String? message;
}

/// What .../email/verify and .../phone/verify both return on success: a
/// short-lived proof of ownership, never a login session — the backend
/// always routes recovery through a human review (ApiConstants
/// .accountRecoveryBaseUrl). [phone] is only set once a phone has been
/// verified (masked, for display).
class RecoveryToken {
  const RecoveryToken({required this.token, required this.expiresIn, this.phone});
  final String token;
  final int expiresIn;
  final String? phone;
}

class RecoveryTokenResult {
  const RecoveryTokenResult({required this.ok, this.token, this.message});
  final bool ok;
  final RecoveryToken? token;
  final String? message;
}

/// Texts/emails a 6-digit code to the email on the account. Unauthenticated
/// (no session exists yet — this is how a locked-out driver starts).
Future<RecoveryResult> sendRecoveryEmailOtp(String email) async {
  try {
    final res = await http
        .post(
          Uri.parse(ApiConstants.recoveryEmailSendEndpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email}),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 200 || res.statusCode == 201) {
      return const RecoveryResult(ok: true);
    }
    return RecoveryResult(ok: false, message: _errorMessage(res.body));
  } catch (e) {
    debugPrint('account recovery: send email otp failed: $e');
    return const RecoveryResult(
      ok: false,
      message: 'Could not reach the server. Check your connection and try again.',
    );
  }
}

/// Redeems the emailed code for a [RecoveryToken].
Future<RecoveryTokenResult> verifyRecoveryEmailOtp(String email, String code) async {
  try {
    final res = await http
        .post(
          Uri.parse(ApiConstants.recoveryEmailVerifyEndpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email, 'code': code}),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 200 || res.statusCode == 201) {
      final token = _parseToken(res.body);
      if (token == null) {
        return const RecoveryTokenResult(
          ok: false,
          message: 'Unexpected response from the server.',
        );
      }
      return RecoveryTokenResult(ok: true, token: token);
    }
    return RecoveryTokenResult(ok: false, message: _errorMessage(res.body));
  } catch (e) {
    debugPrint('account recovery: verify email otp failed: $e');
    return const RecoveryTokenResult(
      ok: false,
      message: 'Could not reach the server. Check your connection and try again.',
    );
  }
}

/// Optional, extra step after the email: proves the account's phone too via
/// a Firebase phone-auth [idToken] (from the secondary app in
/// phone_verify_service.dart, so it never touches whatever Firebase session
/// this device already has), carrying the [recoveryToken] the email step
/// issued. Returns a refreshed token.
Future<RecoveryTokenResult> verifyRecoveryPhone({
  required String recoveryToken,
  required String phone,
  required String idToken,
}) async {
  try {
    final res = await http
        .post(
          Uri.parse(ApiConstants.recoveryPhoneVerifyEndpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'recovery_token': recoveryToken,
            'phone': phone,
            'id_token': idToken,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 200 || res.statusCode == 201) {
      final token = _parseToken(res.body);
      if (token == null) {
        return const RecoveryTokenResult(
          ok: false,
          message: 'Unexpected response from the server.',
        );
      }
      return RecoveryTokenResult(ok: true, token: token);
    }
    return RecoveryTokenResult(ok: false, message: _errorMessage(res.body));
  } catch (e) {
    debugPrint('account recovery: verify phone failed: $e');
    return const RecoveryTokenResult(
      ok: false,
      message: 'Could not reach the server. Check your connection and try again.',
    );
  }
}

/// The always-available fallback: a human-reviewed request. [recoveryToken]
/// is attached when the driver managed to verify email and/or phone first
/// (speeds up the review); null is still accepted when they could prove
/// neither.
Future<RecoveryResult> submitRecoveryRequest({
  String? recoveryToken,
  required String name,
  required String email,
  required String phone,
  required String licenseNumber,
  String? note,
}) async {
  try {
    final res = await http
        .post(
          Uri.parse(ApiConstants.recoveryRequestsEndpoint),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            if (recoveryToken != null && recoveryToken.isNotEmpty)
              'recovery_token': recoveryToken,
            'name': name,
            'email': email,
            'phone_on_file': phone,
            'license_number': licenseNumber,
            if (note != null && note.isNotEmpty) 'note': note,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 200 || res.statusCode == 201) {
      return const RecoveryResult(ok: true);
    }
    return RecoveryResult(ok: false, message: _errorMessage(res.body));
  } catch (e) {
    debugPrint('account recovery: submit request failed: $e');
    return const RecoveryResult(
      ok: false,
      message: 'Could not reach the server. Check your connection and try again.',
    );
  }
}

RecoveryToken? _parseToken(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final token = decoded['recovery_token']?.toString();
    if (token == null || token.isEmpty) return null;
    final expiresIn = decoded['expires_in'];
    return RecoveryToken(
      token: token,
      expiresIn: expiresIn is num ? expiresIn.toInt() : 1800,
      phone: decoded['phone']?.toString(),
    );
  } catch (_) {
    return null;
  }
}

/// The backend hasn't given us its exact error shape yet (invalid code,
/// expired token, account not found) — read whatever's there generically
/// until it does.
String _errorMessage(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final detail = decoded['detail'];
      if (detail is String && detail.trim().isNotEmpty) return detail.trim();
      if (detail is Map) {
        final m = detail['message']?.toString().trim() ?? '';
        if (m.isNotEmpty) return m;
      }
      final message = decoded['message']?.toString().trim();
      if (message != null && message.isNotEmpty) return message;
    }
  } catch (_) {}
  return 'Something went wrong. Please try again.';
}
