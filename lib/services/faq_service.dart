import 'dart:convert';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

/// One FAQ category with its ordered questions, resolved to a single
/// language — what the FAQ screen actually renders.
class FaqCategory {
  FaqCategory({required this.id, required this.name, required this.items});

  final String id;
  final String name;
  final List<FaqItem> items;
}

class FaqItem {
  FaqItem({required this.question, required this.answer});

  final String question;
  final String answer;
}

/// Real FAQ content:
///   GET /faqs/categories -> [{id, slug, order, is_active, translations:[{language,name}]}]
///   GET /faqs?role=&language= -> [{id, category_id, question, answer}]
class FaqService {
  FaqService._();

  static Future<List<FaqCategory>> getFaqs({
    String role = 'driver',
    String language = 'en',
  }) async {
    try {
      final headers = _headers();
      final categoriesUri = Uri.parse(ApiConstants.faqCategoriesEndpoint);
      final faqsUri = Uri.parse(ApiConstants.faqsEndpoint).replace(queryParameters: {
        'role': role,
        'language': language,
      });

      final results = await Future.wait([
        http.get(categoriesUri, headers: headers).timeout(const Duration(seconds: 10)),
        http.get(faqsUri, headers: headers).timeout(const Duration(seconds: 10)),
      ]);
      final catRes = results[0];
      final faqRes = results[1];
      if (catRes.statusCode != 200 || faqRes.statusCode != 200) return [];

      final catList = json.decode(catRes.body) as List;
      final faqList = json.decode(faqRes.body) as List;

      final categories = <String, FaqCategory>{};
      for (final c in catList) {
        if (c is! Map) continue;
        if (c['is_active'] == false) continue;
        final id = (c['id'] ?? '').toString();
        if (id.isEmpty) continue;
        final translations = (c['translations'] as List?) ?? const [];
        String name = (c['slug'] ?? '').toString();
        final match = translations.firstWhere(
          (t) => t is Map && t['language'] == language,
          orElse: () => translations.isNotEmpty ? translations.first : null,
        );
        if (match is Map && (match['name'] as String?)?.isNotEmpty == true) {
          name = match['name'] as String;
        }
        categories[id] = FaqCategory(id: id, name: name, items: []);
      }

      for (final f in faqList) {
        if (f is! Map) continue;
        final categoryId = (f['category_id'] ?? '').toString();
        final question = (f['question'] ?? '').toString();
        final answer = (f['answer'] ?? '').toString();
        if (question.isEmpty) continue;
        final cat = categories[categoryId];
        if (cat != null) {
          cat.items.add(FaqItem(question: question, answer: answer));
        }
      }

      return categories.values.where((c) => c.items.isNotEmpty).toList();
    } catch (_) {
      return [];
    }
  }

  static Map<String, String> _headers() {
    final headers = <String, String>{};
    try {
      final token = Get.find<AuthController>().token.value;
      if (token.isNotEmpty) headers['Authorization'] = 'Bearer $token';
    } catch (_) {}
    return headers;
  }
}
