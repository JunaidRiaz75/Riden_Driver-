import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/Menu/Document/document_expiry.dart';
import 'package:riden_driver_app/models/document_ai_check.dart';
import 'package:riden_driver_app/models/document_expiry_ask.dart';
import 'package:riden_driver_app/models/document_pages.dart';

/// Phase K Item 4 — the driver's onboarding checklist, built from the
/// existing `GET /drivers/documents/checklist` rows (and each vehicle's
/// checklist). The server stays the authority: this only decides how a row
/// is shown (✅ ⏳ ❌), which rows share a card (licence front + back) and
/// when the signed thumbnail links need re-reading.

/// One `{code, message}` from docqc (the stored result or an instant check).
@immutable
class QcIssue {
  const QcIssue(this.code, this.message);

  final String code;
  final String message;

  static const fallbackMessage = 'Please take the photo again.';

  static List<QcIssue> parseList(Object? raw) {
    if (raw is! List) return const [];
    final out = <QcIssue>[];
    for (final r in raw) {
      if (r is Map) {
        final code = r['code']?.toString() ?? '';
        final msg = r['message']?.toString().trim() ?? '';
        if (code.isEmpty && msg.isEmpty) continue;
        out.add(QcIssue(code, msg.isEmpty ? fallbackMessage : msg));
      } else if (r is String && r.isNotEmpty) {
        // Older rows carried the codes only.
        out.add(QcIssue(r, fallbackMessage));
      }
    }
    return out;
  }
}

/// How one document is shown.
enum DocState {
  /// ✅ approved by a person.
  approved,

  /// ⏳ uploaded, waiting for review.
  inReview,

  /// ❌ rejected, expired or re-requested: a new upload is needed.
  needsNewUpload,

  /// Nothing uploaded yet.
  notUploaded,
}

/// One checklist row (one slot of a card).
@immutable
class OnboardingItem {
  const OnboardingItem({
    required this.key,
    required this.label,
    required this.uploaded,
    this.status,
    this.rejectionReason,
    this.fileUrl,
    this.thumbnailUrl,
    this.mimeType,
    this.uploadedAt,
    this.reviewedAt,
    this.qualityCheckPassed,
    this.qualityFailures = const [],
    this.qualityMessage,
    this.attemptCount = 0,
    this.qcType,
    this.group,
    this.slot,
    this.expiresAt,
    this.vehicleId,
    this.shared = false,
    this.actionRequired = false,
    this.description,
    this.pages = const [],
    this.pageRules = const DocumentPageRules(),
    this.missingSides = const [],
    this.submittedExpiry,
    this.exempt = false,
    this.noExpiry = false,
  });

  final String key;
  final String label;
  final bool uploaded;

  /// pending | approved | rejected | expired | requested, or null.
  final String? status;
  final String? rejectionReason;

  /// Short-lived signed links (K0-2). Never cache them: re-read the checklist.
  final String? fileUrl;

  /// Null for a PDF (show an icon).
  final String? thumbnailUrl;
  final String? mimeType;
  final DateTime? uploadedAt;
  final DateTime? reviewedAt;

  /// true passed, false retake advised, null not checked yet / borderline.
  final bool? qualityCheckPassed;
  final List<QcIssue> qualityFailures;
  final String? qualityMessage;
  final int attemptCount;
  final String? qcType;

  /// Rows with the same group share a card; `drivers_licence` holds the
  /// licence `front` and `back` slots.
  final String? group;
  final String? slot;
  final DateTime? expiresAt;

  /// Set for a vehicle's paperwork.
  final String? vehicleId;
  final bool shared;
  final bool actionRequired;
  final String? description;

  /// Every page of the current upload (page 1 first); one page from
  /// `file_url` on an older server.
  final List<DocumentPageInfo> pages;

  /// Sides / page limit / PDF allowed, for the next upload.
  final DocumentPageRules pageRules;

  /// Required sides the current upload lacks (e.g. Back).
  final List<String> missingSides;

  /// The expiry date the driver entered for the current upload.
  final DateTime? submittedExpiry;

  /// Riden marked this document as not needed for this driver: shown faded
  /// ("Not needed for you"), never missing, never the next step, no button.
  /// The staff reason (`exempt_reason`) is never shown.
  final bool exempt;

  /// Approved with no expiry date: "No expiry", never an expiry warning.
  final bool noExpiry;

  static const exemptNote = 'Not needed for you';
  static const noExpiryText = 'No expiry';

  static const licenceGroup = 'drivers_licence';

  bool get isPdf =>
      (mimeType ?? '').toLowerCase() == 'application/pdf' ||
      (fileUrl ?? '').toLowerCase().split('?').first.endsWith('.pdf');

  /// The card this row belongs to: the server's `group`, else inferred for
  /// an older server (docqc's licence type, or a `<key>_back` sibling).
  String get groupKey => (group != null && group!.isNotEmpty) ? group! : key;

  static OnboardingItem fromRow(Map<String, dynamic> row) {
    String? str(String k) {
      final v = row[k]?.toString().trim();
      return (v == null || v.isEmpty || v == 'null') ? null : v;
    }

    final key = str('key') ?? '';
    final qcType = str('qc_type');
    var group = str('group');
    var slot = str('slot');
    if (group == null && qcType != null) {
      if (qcType == 'drivers_licence_front') {
        group = licenceGroup;
        slot = 'front';
      } else if (qcType == 'drivers_licence_back') {
        group = licenceGroup;
        slot = 'back';
      }
    }
    final passed = row['quality_check_passed'];
    final attempts = row['attempt_count'];
    final noExpiry = row['no_expiry'] == true;
    return OnboardingItem(
      key: key,
      label: str('label') ?? key,
      uploaded: row['uploaded'] == true,
      status: str('status'),
      rejectionReason: str('rejection_reason'),
      fileUrl: str('file_url'),
      thumbnailUrl: str('thumbnail_url'),
      mimeType: str('mime_type'),
      uploadedAt: _date(str('uploaded_at')),
      reviewedAt: _date(str('reviewed_at')),
      qualityCheckPassed: passed is bool ? passed : null,
      qualityFailures: QcIssue.parseList(row['quality_check_failures']),
      qualityMessage: str('quality_message'),
      attemptCount: attempts is num ? attempts.toInt() : 0,
      qcType: qcType,
      group: group,
      slot: slot,
      expiresAt: noExpiry ? null : DocumentExpiry.parse(row),
      vehicleId: str('_vehicle_id') ?? str('vehicle_id'),
      shared: row['shared'] == true,
      actionRequired: row['action_required'] == true,
      description: str('description'),
      pages: DocumentPageInfo.listFrom(row),
      pageRules: DocumentPageRules.fromRow(row),
      missingSides: [
        if (row['missing_sides'] is List)
          for (final m in row['missing_sides'] as List)
            if (m != null && m.toString().isNotEmpty) m.toString(),
      ],
      submittedExpiry: noExpiry ? null : DocumentExpiryAsk.submitted(row),
      exempt: row['exempt'] == true,
      noExpiry: noExpiry,
    );
  }

  static DateTime? _date(String? raw) =>
      raw == null ? null : DateTime.tryParse(raw)?.toLocal();

  /// The expiry chip (expired / expiring soon), or null.
  ExpiryChip? expiryChip(DateTime now) => uploaded && !noExpiry
      ? DocumentExpiry.chip(expiresAt, now: now)
      : null;

  bool isExpired(DateTime now) =>
      status == 'expired' || expiryChip(now)?.tone == ExpiryTone.expired;

  DocState state(DateTime now) {
    if (actionRequired || status == 'requested') return DocState.needsNewUpload;
    if (!uploaded) return DocState.notUploaded;
    if (status == 'rejected' || isExpired(now)) return DocState.needsNewUpload;
    if (status == 'approved') return DocState.approved;
    return DocState.inReview;
  }

  /// In review, but docqc advised a retake: show its message and Retake.
  bool qcAdvisesRetake(DateTime now) =>
      state(now) == DocState.inReview && qualityCheckPassed == false;

  /// The specific QC message (the stored summary, else the first failure).
  String? get qcMessage {
    if (qualityMessage != null) return qualityMessage;
    if (qualityFailures.isNotEmpty) return qualityFailures.first.message;
    return null;
  }

  /// Approved but expiring within the warning window: offer Replace.
  bool expiringSoon(DateTime now) {
    final chip = expiryChip(now);
    return chip != null && chip.tone != ExpiryTone.expired;
  }

  /// Whether the driver can (or should) send a file for this row now.
  /// In-review documents stay locked after a successful upload. Rejected,
  /// expired, requested, or expiring documents can still be replaced.
  /// Never for an exempt row (read-only).
  bool canUpload(DateTime now) => !exempt && switch (state(now)) {
    DocState.approved => expiringSoon(now),
    DocState.inReview => false,
    DocState.needsNewUpload || DocState.notUploaded => true,
  };

  /// Label for the row's button, or null when there is none (an exempt
  /// row has none).
  String? actionLabel(DateTime now) => exempt ? null : switch (state(now)) {
    DocState.notUploaded => 'Upload',
    DocState.needsNewUpload => 'Retake',
    DocState.inReview => null,
    DocState.approved => expiringSoon(now) ? 'Replace' : null,
  };

  /// When this row's signed links stop working, or null.
  DateTime? get linksExpireAt {
    final a = signedUrlExpiry(thumbnailUrl);
    final b = signedUrlExpiry(fileUrl);
    if (a == null) return b;
    if (b == null) return a;
    return a.isBefore(b) ? a : b;
  }

  /// `?exp=<epoch seconds>` of a signed `/uploads/...` link, or null.
  static DateTime? signedUrlExpiry(String? url) {
    if (url == null || url.isEmpty) return null;
    final uri = Uri.tryParse(url);
    final exp = int.tryParse(uri?.queryParameters['exp'] ?? '');
    if (exp == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(exp * 1000, isUtc: true);
  }
}

String docStateEmoji(DocState s) => switch (s) {
  DocState.approved => '✅',
  DocState.inReview => '⏳',
  DocState.needsNewUpload => '❌',
  DocState.notUploaded => '⬜',
};

/// One card: a single document, or the licence with its front / back slots.
@immutable
class OnboardingCard {
  const OnboardingCard({
    required this.groupKey,
    required this.label,
    required this.slots,
  });

  final String groupKey;
  final String label;
  final List<OnboardingItem> slots;

  bool get isLicence => groupKey == OnboardingItem.licenceGroup;

  /// More than one slot: label each one (Front / Back).
  bool get multiSlot => slots.length > 1;

  bool contains(String key) => slots.any((s) => s.key == key);

  /// Every slot is exempt: the whole card is "Not needed for you".
  bool get exempt => slots.isNotEmpty && slots.every((s) => s.exempt);

  /// The card's state is its worst slot's: anything to upload first. An
  /// exempt slot never makes the card look unfinished.
  DocState state(DateTime now) {
    final states = slots
        .where((s) => !s.exempt || exempt)
        .map((s) => s.state(now))
        .toSet();
    for (final s in const [
      DocState.needsNewUpload,
      DocState.notUploaded,
      DocState.inReview,
    ]) {
      if (states.contains(s)) return s;
    }
    return DocState.approved;
  }

  static String slotLabel(OnboardingItem item) => switch (item.slot) {
    'front' => 'Front',
    'back' => 'Back',
    _ => item.label,
  };
}

/// Builds the cards from checklist rows, keeping the server's order (a card
/// sits where its first row was).
class OnboardingChecklist {
  const OnboardingChecklist._();

  static List<OnboardingItem> items(Iterable<Map<String, dynamic>> rows) => [
    for (final r in rows)
      if ((r['key']?.toString() ?? '').isNotEmpty) OnboardingItem.fromRow(r),
  ];

  static List<OnboardingCard> cards(Iterable<Map<String, dynamic>> rows) {
    final list = items(rows);
    // An older server without `group`: pair `<key>_back` with `<key>`.
    final keys = {for (final i in list) i.key};
    final inferred = <OnboardingItem>[];
    for (final i in list) {
      if (i.group == null && i.key.endsWith('_back')) {
        final front = i.key.substring(0, i.key.length - '_back'.length);
        if (keys.contains(front)) {
          inferred.add(_regroup(i, front, 'back'));
          continue;
        }
      }
      if (i.group == null && keys.contains('${i.key}_back')) {
        inferred.add(_regroup(i, i.key, 'front'));
        continue;
      }
      inferred.add(i);
    }

    final order = <String>[];
    final byGroup = <String, List<OnboardingItem>>{};
    for (final i in inferred) {
      final g = i.groupKey;
      if (!byGroup.containsKey(g)) order.add(g);
      (byGroup[g] ??= []).add(i);
    }
    return [
      for (final g in order)
        _card(g, byGroup[g]!),
    ];
  }

  static OnboardingItem _regroup(OnboardingItem i, String group, String slot) =>
      OnboardingItem(
        key: i.key,
        label: i.label,
        uploaded: i.uploaded,
        status: i.status,
        rejectionReason: i.rejectionReason,
        fileUrl: i.fileUrl,
        thumbnailUrl: i.thumbnailUrl,
        mimeType: i.mimeType,
        uploadedAt: i.uploadedAt,
        reviewedAt: i.reviewedAt,
        qualityCheckPassed: i.qualityCheckPassed,
        qualityFailures: i.qualityFailures,
        qualityMessage: i.qualityMessage,
        attemptCount: i.attemptCount,
        qcType: i.qcType,
        group: group,
        slot: slot,
        expiresAt: i.expiresAt,
        vehicleId: i.vehicleId,
        shared: i.shared,
        actionRequired: i.actionRequired,
        description: i.description,
        pages: i.pages,
        pageRules: i.pageRules,
        missingSides: i.missingSides,
        submittedExpiry: i.submittedExpiry,
        exempt: i.exempt,
        noExpiry: i.noExpiry,
      );

  static OnboardingCard _card(String group, List<OnboardingItem> slots) {
    int rank(OnboardingItem i) => switch (i.slot) {
      'front' => 0,
      'back' => 1,
      _ => 2,
    };
    final sorted = [...slots]..sort((a, b) => rank(a).compareTo(rank(b)));
    final licence = group == OnboardingItem.licenceGroup;
    final label = sorted.length > 1 && licence
        ? "Driver's licence"
        : sorted.length > 1
            ? _stripSide(sorted.first.label)
            : sorted.first.label;
    return OnboardingCard(groupKey: group, label: label, slots: sorted);
  }

  /// "Driver's licence (front)" → "Driver's licence".
  static String _stripSide(String label) => label
      .replaceAll(RegExp(r'\s*[\(\-–—]\s*(front|back)\s*\)?\s*$', caseSensitive: false), '')
      .trim();

  /// The earliest moment any signed link in [items] stops working.
  static DateTime? linksExpireAt(Iterable<OnboardingItem> items) {
    DateTime? out;
    for (final i in items) {
      final e = i.linksExpireAt;
      if (e != null && (out == null || e.isBefore(out))) out = e;
    }
    return out;
  }

  /// True when the links are gone or about to go ([margin] early), so the
  /// checklist should be re-read before a thumbnail is shown.
  static bool linksStale(
    Iterable<OnboardingItem> items, {
    required DateTime now,
    Duration margin = const Duration(seconds: 30),
  }) {
    final e = linksExpireAt(items);
    return e != null && !now.toUtc().add(margin).isBefore(e);
  }
}

/// The answer of `POST /drivers/documents/check` (advice, never a gate).
@immutable
class DocumentCheckResult {
  const DocumentCheckResult({
    required this.checked,
    this.passed,
    this.verdict,
    this.failures = const [],
    this.warnings = const [],
    this.message,
    this.reason,
    this.qcToken,
    this.ai = DocumentAiCheck.none,
  });

  /// False when nothing was checked (not configured, timeout, unavailable,
  /// a PDF, a type docqc doesn't know): upload normally.
  final bool checked;

  /// False only for a `retake` verdict; borderline (`manual_review`) passes.
  final bool? passed;
  final String? verdict;
  final List<QcIssue> failures;
  final List<QcIssue> warnings;
  final String? message;
  final String? reason;

  /// Sent back with the upload of the same bytes.
  final String? qcToken;

  /// The assistant's read of the same photo ([DocumentAiCheck.none] when
  /// the server is older or the read is off).
  final DocumentAiCheck ai;

  /// docqc's own retake verdict (a server may also clear `passed` for an
  /// assistant problem alone; the verdict tells them apart).
  bool get qualityAdvisesRetake =>
      checked && passed == false && (verdict == null || verdict == 'retake');

  /// Retake first, Upload anyway second: a quality or an assistant problem.
  bool get advisesRetake => qualityAdvisesRetake || ai.hasProblems;

  /// The specific line to show first.
  String get headline {
    if (message != null && message!.isNotEmpty) return message!;
    if (failures.isNotEmpty) return failures.first.message;
    return QcIssue.fallbackMessage;
  }

  /// Every distinct failure message, the headline first.
  List<String> get messages {
    final out = <String>[headline];
    for (final f in failures) {
      if (!out.contains(f.message)) out.add(f.message);
    }
    return out;
  }

  factory DocumentCheckResult.unchecked(String reason) =>
      DocumentCheckResult(checked: false, reason: reason);

  static DocumentCheckResult parse(Object? body) {
    if (body is! Map) return DocumentCheckResult.unchecked('unavailable');
    final checked = body['checked'] == true;
    final passed = body['passed'];
    final token = body['qc_token']?.toString();
    final msg = body['message']?.toString().trim();
    final ai = DocumentAiCheck.parse(body['ai']);
    return DocumentCheckResult(
      checked: checked,
      passed: checked && passed is bool ? passed : null,
      verdict: body['verdict']?.toString(),
      failures: QcIssue.parseList(body['failures']),
      warnings: QcIssue.parseList(body['warnings']),
      message: (msg == null || msg.isEmpty) ? null : msg,
      reason: body['reason']?.toString(),
      // Sent back whenever present: also when docqc was down but the read
      // ran (the token stops the file being read a second time).
      qcToken: token != null && token.isNotEmpty ? token : null,
      ai: ai,
    );
  }
}
