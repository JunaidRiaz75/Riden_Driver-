import 'package:flutter/foundation.dart';
import 'package:http_parser/http_parser.dart';
import 'package:riden_driver_app/utils/image_type.dart';

/// Multi-page documents (2026-11-29): a document upload is one or more pages
/// (a licence's Front and Back, a multi-page insurance policy). The
/// checklist rows say how many pages a requirement takes and which labelled
/// sides it needs; an upload sends every page at once and replaces the set
/// on file. Everything here is additive: an older server sends none of the
/// new fields and gets one page, as before.

/// The 10 MB per-file limit the API enforces, checked before upload.
const int maxDocumentPageBytes = 10 * 1024 * 1024;

/// All pages of one upload together. Cloud Run refuses a request over 32 MiB
/// with its own 413 page (review 2026-11-30), so stay well under it.
const int maxDocumentUploadBytes = 28 * 1024 * 1024;

/// `%PDF` at the start of the file.
bool isPdfBytes(Uint8List bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x25 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x44 &&
    bytes[3] == 0x46;

/// The type a page is declared as: PDF, PNG or JPEG (anything else is still
/// declared JPEG, as before, and the server answers for it).
MediaType documentPageType(Uint8List bytes) => isPdfBytes(bytes)
    ? MediaType('application', 'pdf')
    : imageTypeOf(bytes) ?? MediaType('image', 'jpeg');

/// What a requirement allows, from its checklist row.
@immutable
class DocumentPageRules {
  const DocumentPageRules({
    this.sides = const [],
    this.maxPages = defaultMaxPages,
    this.acceptsPdf = true,
  });

  static const defaultMaxPages = 10;

  /// Labelled pages that must all be there, e.g. `["Front", "Back"]`.
  final List<String> sides;
  final int maxPages;
  final bool acceptsPdf;

  /// Missing fields fall back safely: no `sides` → none; no `max_pages` →
  /// 10; no `accepts_pdf` → false for a photo-only (`is_image`)
  /// requirement, otherwise true.
  factory DocumentPageRules.fromRow(Map<String, dynamic>? row) {
    if (row == null) return const DocumentPageRules();
    final rawSides = row['sides'];
    final sides = <String>[
      if (rawSides is List)
        for (final s in rawSides)
          if (s != null && s.toString().trim().isNotEmpty) s.toString().trim(),
    ];
    final rawMax = row['max_pages'];
    var max = rawMax is num ? rawMax.toInt() : defaultMaxPages;
    if (max < 1) max = 1;
    if (max < sides.length) max = sides.length;
    final pdf = row['accepts_pdf'];
    return DocumentPageRules(
      sides: List.unmodifiable(sides),
      maxPages: max,
      acceptsPdf: pdf is bool ? pdf : row['is_image'] != true,
    );
  }

  bool get hasSides => sides.isNotEmpty;

  /// File extensions the Files picker offers.
  List<String> get fileExtensions => [
    'jpg',
    'jpeg',
    'png',
    if (acceptsPdf) 'pdf',
  ];
}

/// One page already on file (read-only; its links are short-lived).
@immutable
class DocumentPageInfo {
  const DocumentPageInfo({
    required this.url,
    this.thumbnailUrl,
    this.mimeType,
    this.label,
  });

  final String url;

  /// Null for a PDF (show an icon).
  final String? thumbnailUrl;
  final String? mimeType;
  final String? label;

  bool get isPdf =>
      (mimeType ?? '').toLowerCase() == 'application/pdf' ||
      url.toLowerCase().split('?').first.endsWith('.pdf');

  /// Every page of the current upload, page 1 first: the row's `pages`, or
  /// (an older server) one page from `file_url`.
  static List<DocumentPageInfo> listFrom(Map<String, dynamic> row) {
    String? str(Object? v) {
      final s = v?.toString().trim();
      return (s == null || s.isEmpty || s == 'null') ? null : s;
    }

    final raw = row['pages'];
    if (raw is List) {
      return [
        for (final p in raw)
          if (p is Map && str(p['url']) != null)
            DocumentPageInfo(
              url: str(p['url'])!,
              thumbnailUrl: str(p['thumbnail_url']),
              mimeType: str(p['mime_type']),
              label: str(p['label']),
            ),
      ];
    }
    final file = str(row['file_url']);
    if (file == null) return const [];
    return [
      DocumentPageInfo(
        url: file,
        thumbnailUrl: str(row['thumbnail_url']),
        mimeType: str(row['mime_type']),
      ),
    ];
  }
}

/// One page the driver picked (photo or file), held in memory until Submit.
@immutable
class DocumentPage {
  const DocumentPage({required this.bytes, required this.name});

  final Uint8List bytes;

  /// The file's own name (shown under a PDF's icon).
  final String name;

  bool get isPdf => isPdfBytes(bytes);
  bool get isImage => imageTypeOf(bytes) != null;
}

/// Why a picked file can't be a page, or null when it can.
String? documentPageProblem(Uint8List bytes, {required bool acceptsPdf}) {
  if (bytes.isEmpty) return "That file couldn't be read. Please try another.";
  if (bytes.length > maxDocumentPageBytes) {
    return 'That file is over 10 MB. Please choose a smaller file or take a photo instead.';
  }
  if (isPdfBytes(bytes)) {
    return acceptsPdf
        ? null
        : 'This document needs a photo. Please take a photo or choose a JPG or PNG.';
  }
  if (imageTypeOf(bytes) == null) {
    return acceptsPdf
        ? 'Please choose a JPG, PNG or PDF file.'
        : 'Please choose a JPG or PNG photo.';
  }
  return null;
}

/// The pages being put together on the upload sheet: one slot per required
/// side (Front, Back) first, then any extra pages, up to the limit.
class DocumentPagesDraft {
  DocumentPagesDraft(this.rules)
    : _sides = List<DocumentPage?>.filled(rules.sides.length, null);

  final DocumentPageRules rules;
  final List<DocumentPage?> _sides;
  final List<DocumentPage> _extras = [];

  List<DocumentPage?> get sideSlots => List.unmodifiable(_sides);
  List<DocumentPage> get extras => List.unmodifiable(_extras);

  /// Every picked page in upload order (sides, then extras).
  List<DocumentPage> get pages => [
    ..._sides.whereType<DocumentPage>(),
    ..._extras,
  ];

  int get count => pages.length;

  /// Page 1 (the one the instant check and `qc_token` are for).
  DocumentPage? get first => pages.firstOrNull;

  /// Room for another extra page (the sides keep their own slots).
  bool get canAddPage => _sides.length + _extras.length < rules.maxPages;

  void setSide(int i, DocumentPage page) => _sides[i] = page;
  void clearSide(int i) => _sides[i] = null;

  bool addExtra(DocumentPage page) {
    if (!canAddPage) return false;
    _extras.add(page);
    return true;
  }

  void removeExtra(int i) => _extras.removeAt(i);

  /// The sides still empty.
  List<String> get missingSides => [
    for (var i = 0; i < _sides.length; i++)
      if (_sides[i] == null) rules.sides[i],
  ];

  /// What still stops Submit, or null when the set can be sent.
  String? get blocker {
    final missing = missingSides;
    if (missing.isNotEmpty) {
      return missing.length == rules.sides.length && missing.length > 1
          ? 'Add the ${missing.join(' and ')} of the document.'
          : 'Add the ${missing.join(' and ')} too.';
    }
    if (count == 0) return 'Add at least one page.';
    if (count > rules.maxPages) {
      return 'A document can have at most ${rules.maxPages} pages.';
    }
    if (totalBytes > maxDocumentUploadBytes) {
      return 'These pages are too large to send together (over 28 MB). '
          'Retake the photos or use smaller files.';
    }
    return null;
  }

  bool get canSubmit => blocker == null;

  /// Size of every page together, in bytes.
  int get totalBytes => [
    for (final p in _sides)
      if (p != null) p.bytes.length,
    for (final p in _extras) p.bytes.length,
  ].fold(0, (a, b) => a + b);

  /// One label per page, page 1 first (sides by name, extras blank), or
  /// null when nothing is labelled (then no `page_labels` are sent).
  List<String>? get labels {
    if (_sides.isEmpty) return null;
    return [
      for (var i = 0; i < _sides.length; i++)
        if (_sides[i] != null) rules.sides[i],
      for (final _ in _extras) '',
    ];
  }
}
