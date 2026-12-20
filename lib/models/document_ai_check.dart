import 'package:flutter/foundation.dart';

/// One thing the assistant's read of the photo found, as
/// `POST /drivers/documents/check` sends it under `ai.problems`.
/// Advice only: the driver can always upload anyway.
@immutable
class DocumentAiProblem {
  const DocumentAiProblem(this.code, this.message, {this.field});

  final String code;

  /// The field it is about (`expiry_date`, `full_name`, …), or null.
  final String? field;

  /// Plain words for the driver; shown as sent.
  final String message;

  /// Staff-only codes never shown to the driver (the server doesn't send
  /// them; dropped here too).
  static const staffOnly = {'LICENCE_FORMAT'};

  /// When a problem arrives without words.
  static String fallbackFor(String code) {
    switch (code) {
      case 'DOCUMENT_TYPE_MISMATCH':
        return "This doesn't look like the right document. Check you chose the right one.";
      case 'EXPIRY_IN_PAST':
        return 'This document has expired. Please upload a current one.';
      case 'NAME_MISMATCH':
        return "The name on this document doesn't match your account name.";
      case 'PLATE_MISMATCH':
        return "The plate on this document doesn't match your car's plate.";
      case 'FIELD_UNREADABLE':
        return "We couldn't read part of this document. Retake it in good, even light.";
      default:
        return 'Please check this document before you upload it.';
    }
  }

  static List<DocumentAiProblem> parseList(Object? raw) {
    if (raw is! List) return const [];
    final out = <DocumentAiProblem>[];
    for (final r in raw) {
      if (r is! Map) continue;
      final code = r['code']?.toString().trim() ?? '';
      if (code.isEmpty || staffOnly.contains(code)) continue;
      final msg = r['message']?.toString().trim() ?? '';
      final field = r['field']?.toString().trim();
      out.add(DocumentAiProblem(
        code,
        msg.isEmpty ? fallbackFor(code) : msg,
        field: (field == null || field.isEmpty) ? null : field,
      ));
    }
    return out;
  }
}

/// The `ai` part of the check answer. Older servers send no `ai` key and
/// a server with the read switched off sends `checked: false`: both are
/// [none], and the sheet behaves exactly as without it.
@immutable
class DocumentAiCheck {
  const DocumentAiCheck({this.checked = false, this.problems = const []});

  static const none = DocumentAiCheck();

  /// True when the assistant read the photo.
  final bool checked;

  /// What it found (only when [checked]).
  final List<DocumentAiProblem> problems;

  bool get hasProblems => problems.isNotEmpty;

  static DocumentAiCheck parse(Object? raw) {
    if (raw is! Map || raw['checked'] != true) return none;
    return DocumentAiCheck(
      checked: true,
      problems: DocumentAiProblem.parseList(raw['problems']),
    );
  }
}
