import 'dart:convert';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

/// Real legal document content:
///   GET /legal/{doc_type}?market_id=&language=
///     -> {doc_type, version, title, body, body_url, language}
///
/// Same market_id already used for Terms & Conditions elsewhere in this app.
class LegalService {
  LegalService._();

  /// Winnipeg — only when the driver's own market can't be found at all.
  static const String _fallbackMarketId = '6a59e297d1bcd744f9471538';

  /// The driver's own market (cached at signup, else from /users/me); legal
  /// docs fall back to the global document server-side when the market has
  /// none.
  static Future<String> _marketId() async {
    try {
      final id = await Get.find<AuthController>().ensureDriverMarketId();
      if (id.isNotEmpty) return id;
    } catch (_) {}
    return _fallbackMarketId;
  }

  static Future<Map<String, dynamic>?> getDocument({
    String docType = 'privacy_policy',
    String language = 'en',
  }) async {
    try {
      final headers = <String, String>{};
      try {
        final token = Get.find<AuthController>().token.value;
        if (token.isNotEmpty) headers['Authorization'] = 'Bearer $token';
      } catch (_) {}
      final uri = Uri.parse(ApiConstants.legalDocumentEndpoint(docType)).replace(queryParameters: {
        'market_id': await _marketId(),
        'language': language,
      });
      final response = await http.get(uri, headers: headers).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
