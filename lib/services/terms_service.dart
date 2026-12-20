import 'dart:convert';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

/// Real Terms & Conditions status/acceptance:
///   GET  /users/me/terms-status?market_id=&role=&language=
///   POST /users/me/terms/accept {market_id, role}
///
/// market_id identifies which operating market's terms apply — confirmed
/// live against the backend (the market whose terms were actually published/
/// updated), which is a different id than the ride/pricing market_id used
/// elsewhere in the app.
class TermsService {
  TermsService._();

  /// Winnipeg — only when the driver's own market can't be found at all
  /// (no cached id and a server that doesn't report one on /users/me).
  static const String _fallbackMarketId = '6a59e297d1bcd744f9471538';

  /// The driver's own market: the id cached at signup, else the one
  /// /users/me reports (logout wipes the cache, so a re-login relies on
  /// that). Terms are per market, so a Vancouver driver must not accept
  /// Winnipeg's.
  static Future<String> _marketId() async {
    try {
      final id = await Get.find<AuthController>().ensureDriverMarketId();
      if (id.isNotEmpty) return id;
    } catch (_) {}
    return _fallbackMarketId;
  }

  static Future<Map<String, dynamic>?> getStatus({
    String role = 'driver',
    String language = 'en',
  }) async {
    try {
      final token = Get.find<AuthController>().token.value;
      final uri = Uri.parse(ApiConstants.termsStatusEndpoint).replace(queryParameters: {
        'market_id': await _marketId(),
        'role': role,
        'language': language,
      });
      final response = await http
          .get(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// True on real success, and also when the backend has no published terms
  /// document for this market/role yet (confirmed live: 400 "No published
  /// terms for this market/role.") — that's a content gap on the admin
  /// side, not something the driver did wrong, so it shouldn't block
  /// registration. Any other failure (auth, network, server error) still
  /// returns false.
  static Future<bool> accept({String role = 'driver'}) async {
    try {
      final token = Get.find<AuthController>().token.value;
      final response = await http
          .post(
            Uri.parse(ApiConstants.termsAcceptEndpoint),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: json.encode({'market_id': await _marketId(), 'role': role}),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) return true;
      if (response.statusCode == 400 &&
          response.body.toLowerCase().contains('no published terms')) {
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}
