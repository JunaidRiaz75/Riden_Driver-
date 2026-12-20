import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/Menu/Document/document_expiry.dart';
import 'package:riden_driver_app/services/document_expiry_push.dart';

/// How loudly an expiring document is shown.
enum DocumentUrgency {
  /// More than [DocumentExpiry.warnDays] away.
  none,

  /// Within [DocumentExpiry.warnDays]: an amber, dismissible banner.
  warning,

  /// Within [DocumentExpiry.criticalDays] (or already expired): a red,
  /// non-dismissible banner.
  critical,
}

/// One document with an expiry date: its type, when it expires and how many
/// calendar days are left.
///
/// Built from what the API really returns (a checklist row: `key`, `label`,
/// `expiry_date`) and also from the brief's shape (`type`, `expires_at`,
/// `days_remaining`). `daysRemaining` is always counted here from the date, on
/// calendar days, DST-safe, exactly as the Documents sheet counts them - a
/// supplied `days_remaining` is not trusted over the date. Negative once the
/// expiry day is over, 0 on the last valid day.
@immutable
class DriverDocumentStatus {
  const DriverDocumentStatus({
    required this.type,
    required this.label,
    required this.expiresAt,
    required this.daysRemaining,
    this.vehicleId,
  });

  /// The document's key, e.g. `drivers_license`.
  final String type;

  /// Its human name ("Driver's licence"); falls back to a tidied [type].
  final String label;
  final DateTime expiresAt;
  final int daysRemaining;

  /// Set for a vehicle document (insurance, registration), null for the
  /// driver's own.
  final String? vehicleId;

  bool get isExpired => daysRemaining < 0;

  DocumentUrgency get urgency {
    if (daysRemaining <= DocumentExpiry.criticalDays) {
      return DocumentUrgency.critical;
    }
    if (daysRemaining <= DocumentExpiry.warnDays) return DocumentUrgency.warning;
    return DocumentUrgency.none;
  }

  bool get isCritical => urgency == DocumentUrgency.critical;

  /// Only the amber banner can be dismissed.
  bool get isDismissible => urgency == DocumentUrgency.warning;

  String get displayLabel =>
      label.trim().isNotEmpty ? label.trim() : DocumentExpiryPush.documentName(type);

  /// The expiry's calendar day, `yyyy-MM-dd`.
  String get expiresOn {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${expiresAt.year.toString().padLeft(4, '0')}-${two(expiresAt.month)}-${two(expiresAt.day)}';
  }

  /// The store key a dismissal is remembered under:
  /// `dismissed_doc_{type}_{expires_at}`. A different expiry date is a
  /// different key, so a renewed document is never hidden by an old dismissal;
  /// a vehicle document carries its vehicle so two cars do not share one.
  String get dismissKey =>
      'dismissed_doc_${vehicleId == null ? '' : '${vehicleId}_'}${type}_$expiresOn';

  DriverDocumentStatus withDaysFrom(DateTime now) => DriverDocumentStatus(
    type: type,
    label: label,
    expiresAt: expiresAt,
    daysRemaining: DocumentExpiry.daysUntil(expiresAt, now: now),
    vehicleId: vehicleId,
  );

  /// Null for a row with no type or no readable expiry (a document that never
  /// expires, or one whose date can't be read, shows nothing).
  static DriverDocumentStatus? tryParse(
    Object? json, {
    required DateTime now,
    String? vehicleId,
  }) {
    if (json is! Map) return null;
    final map = Map<String, dynamic>.from(json);
    final type = (map['type'] ?? map['key'] ?? map['document_type'])
        ?.toString()
        .trim();
    if (type == null || type.isEmpty) return null;
    // "No expiry" and documents Riden says this driver doesn't need never
    // warn about an expiry.
    if (map['no_expiry'] == true || map['exempt'] == true) return null;
    final expiresAt = DocumentExpiry.parse(map);
    if (expiresAt == null) return null;
    return DriverDocumentStatus(
      type: type,
      label: (map['label'] ?? map['name'] ?? '').toString(),
      expiresAt: expiresAt,
      daysRemaining: DocumentExpiry.daysUntil(expiresAt, now: now),
      vehicleId: vehicleId ?? map['vehicle_id']?.toString(),
    );
  }

  /// For the cache in the key-value store.
  Map<String, Object?> toJson() => {
    'type': type,
    'label': label,
    'expires_at': expiresAt.toIso8601String(),
    'vehicle_id': vehicleId,
  };

  @override
  bool operator ==(Object other) =>
      other is DriverDocumentStatus &&
      other.type == type &&
      other.expiresAt == expiresAt &&
      other.vehicleId == vehicleId &&
      other.daysRemaining == daysRemaining;

  @override
  int get hashCode => Object.hash(type, expiresAt, vehicleId, daysRemaining);

  @override
  String toString() => 'DriverDocumentStatus($type, $expiresOn, $daysRemaining d)';
}
