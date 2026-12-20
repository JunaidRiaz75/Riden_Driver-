import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';

class EmailRecoveryOtpResult {
  const EmailRecoveryOtpResult({
    required this.ok,
    this.message,
    this.recoveryToken,
  });

  final bool ok;
  final String? message;
  final String? recoveryToken;
}

typedef EmailRecoverySend =
    Future<EmailRecoveryOtpResult> Function(String email);
typedef EmailRecoveryVerify =
    Future<EmailRecoveryOtpResult> Function(String email, String code);
typedef RecoveryPhoneVerify =
    Future<EmailRecoveryOtpResult> Function({
      required String recoveryToken,
      required String phone,
      required String idToken,
    });
typedef RecoveryRequestSubmit =
    Future<EmailRecoveryOtpResult> Function({
      required String recoveryToken,
      required String name,
      required String email,
      required String phoneOnFile,
      required String licenseNumber,
      required String note,
    });

Future<EmailRecoveryOtpResult> sendRecoveryEmailOtp(String email) async {
  try {
    final response = await http
        .post(
          Uri.parse(ApiConstants.recoveryEmailSendEndpoint),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({'email': email}),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return const EmailRecoveryOtpResult(ok: true);
    }
    return EmailRecoveryOtpResult(
      ok: false,
      message: _errorMessage(response.statusCode, response.body),
    );
  } catch (e) {
    debugPrint('email recovery send failed: $e');
    return const EmailRecoveryOtpResult(
      ok: false,
      message:
          'Could not reach the server. Check your connection and try again.',
    );
  }
}

Future<EmailRecoveryOtpResult> verifyRecoveryEmailOtp(
  String email,
  String code,
) async {
  try {
    final response = await http
        .post(
          Uri.parse(ApiConstants.recoveryEmailVerifyEndpoint),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({'email': email, 'code': code}),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = decodeJson(response.body);
      final token = stringValue(decoded, 'recovery_token');
      if (token.isEmpty) {
        return const EmailRecoveryOtpResult(
          ok: false,
          message: 'The server did not return a recovery token.',
        );
      }
      return EmailRecoveryOtpResult(ok: true, recoveryToken: token);
    }
    return EmailRecoveryOtpResult(
      ok: false,
      message: _errorMessage(response.statusCode, response.body),
    );
  } catch (e) {
    debugPrint('email recovery verify failed: $e');
    return const EmailRecoveryOtpResult(
      ok: false,
      message:
          'Could not reach the server. Check your connection and try again.',
    );
  }
}

Future<EmailRecoveryOtpResult> verifyRecoveryPhoneOtp({
  required String recoveryToken,
  required String phone,
  required String idToken,
}) async {
  try {
    final response = await http
        .post(
          Uri.parse(ApiConstants.recoveryPhoneVerifyEndpoint),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'recovery_token': recoveryToken,
            'phone': phone,
            'id_token': idToken,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = decodeJson(response.body);
      final token = stringValue(decoded, 'recovery_token');
      if (token.isEmpty) {
        return const EmailRecoveryOtpResult(
          ok: false,
          message: 'The server did not return an updated recovery token.',
        );
      }
      return EmailRecoveryOtpResult(ok: true, recoveryToken: token);
    }
    return EmailRecoveryOtpResult(
      ok: false,
      message: _errorMessage(response.statusCode, response.body),
    );
  } catch (e) {
    debugPrint('recovery phone verify failed: $e');
    return const EmailRecoveryOtpResult(
      ok: false,
      message:
          'Could not reach the server. Check your connection and try again.',
    );
  }
}

Future<EmailRecoveryOtpResult> submitRecoveryRequest({
  required String recoveryToken,
  required String name,
  required String email,
  required String phoneOnFile,
  required String licenseNumber,
  required String note,
}) async {
  try {
    final response = await http
        .post(
          Uri.parse(ApiConstants.recoveryRequestsEndpoint),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'recovery_token': recoveryToken,
            'name': name,
            'email': email,
            'phone_on_file': phoneOnFile,
            'license_number': licenseNumber,
            'note': note,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return const EmailRecoveryOtpResult(ok: true);
    }
    return EmailRecoveryOtpResult(
      ok: false,
      message: _errorMessage(response.statusCode, response.body),
    );
  } catch (e) {
    debugPrint('recovery request failed: $e');
    return const EmailRecoveryOtpResult(
      ok: false,
      message:
          'Could not reach the server. Check your connection and try again.',
    );
  }
}

Object? decodeJson(String body) {
  try {
    return jsonDecode(body);
  } catch (_) {
    return null;
  }
}

String stringValue(Object? decoded, String key) {
  if (decoded is! Map) return '';
  return decoded[key]?.toString().trim() ?? '';
}

String _errorMessage(int statusCode, String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final detail = decoded['detail'];
      if (detail is String && detail.trim().isNotEmpty) {
        return detail.trim();
      }
      if (detail is Map) {
        final message = detail['message']?.toString().trim() ?? '';
        if (message.isNotEmpty) return message;
      }
    }
  } catch (_) {}
  return statusCode == 400 || statusCode == 401
      ? 'That code is not valid. Check it and try again.'
      : 'Could not verify the email (HTTP $statusCode). Please try again.';
}
