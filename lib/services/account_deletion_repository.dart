import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';

/// Step 1 result — what the driver is about to lose, and the short-lived
/// token that authorises step 2.
class DeletionVerification {
  const DeletionVerification({
    required this.deletionToken,
    required this.expiresIn,
    required this.willDelete,
    required this.willRetain,
  });

  final String deletionToken;

  /// Seconds the token stays valid (600 on the server today).
  final int expiresIn;

  /// Server-authored copy describing exactly what is removed and what is kept.
  /// Rendered verbatim: the backend owns this wording, not the app.
  final List<String> willDelete;
  final List<String> willRetain;

  factory DeletionVerification.fromJson(Map<String, dynamic> j) =>
      DeletionVerification(
        deletionToken: (j['deletion_token'] ?? '').toString(),
        expiresIn: (j['expires_in'] as num?)?.toInt() ?? 600,
        willDelete: _lines(j['will_delete']),
        willRetain: _lines(j['will_retain']),
      );

  static List<String> _lines(dynamic v) => v is List
      ? v.map((e) => e.toString()).where((s) => s.trim().isNotEmpty).toList()
      : const [];
}

/// Outcome of either step. [blocked] means the server refused because
/// something must finish first — an active trip, an unsettled balance — and
/// the driver stays signed in.
class DeletionResult<T> {
  const DeletionResult._({this.data, this.error, this.statusCode});

  final T? data;
  final String? error;
  final int? statusCode;

  bool get ok => data != null;

  /// 409 ACCOUNT_DELETE_BLOCKED.
  bool get blocked => statusCode == 409;

  /// Wrong password, or a Firebase token the server wouldn't accept.
  bool get badCredentials => statusCode == 401 || statusCode == 403;

  factory DeletionResult.success(T value) => DeletionResult._(data: value);
  factory DeletionResult.failure(String message, int? code) =>
      DeletionResult._(error: message, statusCode: code);
}

/// Account deletion, in the two steps the backend requires.
///
///   POST /users/me/delete/verify  — re-authenticate, get a 10-minute token
///   POST /users/me/delete         — confirm with that token + "DELETE"
///
/// Deletion is not immediate: the account enters a 30-day grace period during
/// which signing in cancels it. Nothing is purged until that elapses.
class AccountDeletionRepository {
  const AccountDeletionRepository(this._token);

  /// Bearer token for the currently signed-in driver.
  final String _token;

  /// Step 1. Exactly one of [password] or [idToken] — password for accounts
  /// that have one, a Firebase id_token (phone auth) for social accounts.
  Future<DeletionResult<DeletionVerification>> verify({
    String? password,
    String? idToken,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(ApiConstants.deleteAccountVerifyEndpoint),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({
          if (password != null && password.isNotEmpty) 'password': password,
          if (idToken != null && idToken.isNotEmpty) 'id_token': idToken,
        }),
      );
      final data = response.body.isNotEmpty ? json.decode(response.body) : null;
      if (response.statusCode == 200 && data is Map<String, dynamic>) {
        final v = DeletionVerification.fromJson(data);
        if (v.deletionToken.isEmpty) {
          return DeletionResult.failure('No deletion token returned.', 200);
        }
        return DeletionResult.success(v);
      }
      return DeletionResult.failure(_errorMessage(data), response.statusCode);
    } catch (e) {
      debugPrint('delete.verify error: ${e.runtimeType}');
      return DeletionResult.failure('Could not reach the server.', null);
    }
  }

  /// Step 2. [confirmation] must be the literal string "DELETE"; the server
  /// rejects anything else with a 422 before its handler runs, so a stray tap
  /// cannot delete an account.
  Future<DeletionResult<String>> confirm({
    required String deletionToken,
    String? reason,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(ApiConstants.deleteAccountEndpoint),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({
          'deletion_token': deletionToken,
          'confirmation': 'DELETE',
          if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        }),
      );
      final data = response.body.isNotEmpty ? json.decode(response.body) : null;
      if (response.statusCode == 200 && data is Map && data['deleted'] == true) {
        return DeletionResult.success(
            (data['message'] ?? 'Your account has been scheduled for deletion.')
                .toString());
      }
      return DeletionResult.failure(_errorMessage(data), response.statusCode);
    } catch (e) {
      debugPrint('delete.confirm error: ${e.runtimeType}');
      return DeletionResult.failure('Could not reach the server.', null);
    }
  }

  /// FastAPI error bodies are `{"detail": "..."}` or `{"detail": {"message": "..."}}`.
  String _errorMessage(dynamic data) {
    if (data is Map) {
      final detail = data['detail'];
      if (detail is String) return detail;
      if (detail is Map) {
        final m = detail['message'] ?? detail['code'];
        if (m != null) return m.toString();
      }
      final message = data['message'];
      if (message != null) return message.toString();
    }
    return 'The server did not confirm the request.';
  }
}
