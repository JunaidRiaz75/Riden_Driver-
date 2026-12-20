import 'package:flutter/foundation.dart';

/// The driver's own document checklist, as `GET /drivers/documents/checklist`
/// returns it. The server scopes it to the market on the driver's profile,
/// so the app no longer needs a market id of its own to know which
/// documents are required (the one cached on the phone is wiped by logout).
@immutable
class DriverDocumentChecklist {
  /// One row per document: `key`, `label`, `description`, `uploaded`,
  /// `status`, `rejection_reason`, `expires_at`, `source`.
  final List<Map<String, dynamic>> documents;

  /// False when the account has no market yet, so the empty list means
  /// "nothing is required yet" rather than "nothing is missing".
  final bool marketAssigned;

  const DriverDocumentChecklist({
    required this.documents,
    required this.marketAssigned,
  });

  /// Parses the checklist body. The server lists the market's standard
  /// documents first, then admin requests; a request for a key that is
  /// already a standard document repeats it, so only the first row per key
  /// is kept. Null when the body isn't a checklist at all.
  static DriverDocumentChecklist? parse(dynamic body) {
    if (body is! Map) return null;
    final raw = body['documents'];
    if (raw is! List) return null;
    final seen = <String>{};
    final rows = <Map<String, dynamic>>[];
    for (final item in raw.whereType<Map>()) {
      final key = item['key']?.toString() ?? '';
      if (key.isEmpty || !seen.add(key)) continue;
      rows.add(documentRow(Map<String, dynamic>.from(item)));
    }
    return DriverDocumentChecklist(
      documents: rows,
      // Older servers didn't send the flag; a non-empty list implies a market.
      marketAssigned: body['market_assigned'] is bool
          ? body['market_assigned'] as bool
          : rows.isNotEmpty,
    );
  }

  /// The row shape the Documents screens render, from one checklist item
  /// (driver or vehicle checklist; both share these keys, plus the optional
  /// `action_required`, `shared` and `vehicle_id` of the gaps contract, which
  /// pass through only when the server sends them).
  static Map<String, dynamic> documentRow(Map<String, dynamic> item) {
    final key = item['key']?.toString() ?? '';
    final label = item['label']?.toString() ?? '';
    return {
      'key': key,
      'label': label.isEmpty ? key : label,
      'description': item['description']?.toString() ?? '',
      'source': item['source']?.toString() ?? 'standard',
      'uploaded': item['uploaded'] == true,
      'status': item['status']?.toString(),
      'rejection_reason': item['rejection_reason']?.toString(),
      // The backend has used a few key names for the expiry date across
      // document types, so accept any of them; a missing value means
      // "never expires" rather than a wrong warning.
      // "No expiry" (2026-12-10): approved without an expiry date, so no
      // date is shown or warned about whatever the row still carries.
      'expires_at': item['no_expiry'] == true
          ? null
          : item['expires_at']?.toString() ??
              item['expiry_date']?.toString() ??
              item['expiration_date']?.toString() ??
              item['valid_until']?.toString(),
      // Phase K Item 4 (additive): signed file / thumbnail links, review
      // times, the docqc result and the licence front/back grouping. See
      // OnboardingItem.fromRow.
      for (final k in _onboardingKeys)
        if (item.containsKey(k)) k: item[k],
    };
  }

  static const _onboardingKeys = [
    'file_url',
    'thumbnail_url',
    'mime_type',
    'uploaded_at',
    'reviewed_at',
    'quality_check_passed',
    'quality_check_failures',
    'quality_message',
    'attempt_count',
    'qc_type',
    'group',
    'slot',
    'action_required',
    'shared',
    'vehicle_id',
    // Multi-page documents (additive): every page of the upload, the
    // labelled sides it needs, the page limit and whether a PDF is allowed.
    'pages',
    'page_count',
    'sides',
    'missing_sides',
    'max_pages',
    'accepts_pdf',
    'is_image',
    // Driver-entered expiry (additive): whether the upload asks for one and
    // the date entered for the current upload.
    'asks_expiry',
    'submitted_expiry_date',
    // Per-driver exemption and "no expiry" (2026-12-10, additive; missing
    // means false). `exempt_reason` is staff-internal and never kept.
    'exempt',
    'no_expiry',
  ];

  /// Folds the open admin requests (`GET /drivers/documents/requests`) into
  /// [rows]. A request for a document already listed is a re-upload ask, so
  /// that row flips to "requested" with the reviewer's note; a request for
  /// anything else gets its own row. Fulfilled requests are ignored.
  static List<Map<String, dynamic>> withRequests(
    List<Map<String, dynamic>> rows,
    dynamic requestsBody,
  ) {
    final merged = [...rows];
    if (requestsBody is! List) return merged;
    for (final raw in requestsBody) {
      if (raw is! Map) continue;
      if (raw['fulfilled'] == true) continue;
      final key = raw['key']?.toString() ?? '';
      if (key.isEmpty) continue;
      final note = raw['note']?.toString() ?? '';
      final i = merged.indexWhere((d) => d['key'] == key);
      if (i >= 0) {
        merged[i] = {
          ...merged[i],
          'uploaded': false,
          'status': 'requested',
          'rejection_reason':
              note.isEmpty ? 'Please upload this document again.' : note,
        };
        continue;
      }
      merged.add({
        'key': key,
        'label': raw['label']?.toString() ?? key,
        'description': note,
        'source': 'requested',
        'uploaded': false,
        'status': raw['status']?.toString(),
        'rejection_reason': note.isEmpty ? null : note,
      });
    }
    return merged;
  }

  /// The rows of a vehicle's checklist
  /// (`GET /driver/vehicle/{id}/documents/checklist`), already scoped by the
  /// server to the market of the vehicle's driver.
  static List<Map<String, dynamic>> vehicleRows(dynamic body) {
    if (body is! Map) return const [];
    final raw = body['documents'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => documentRow(Map<String, dynamic>.from(e)))
        .where((d) => (d['key'] as String).isNotEmpty)
        .toList();
  }
}
