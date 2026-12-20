import 'package:flutter/foundation.dart';

/// What the button in a staff message pop-up opens (`action.type`).
enum StaffActionType {
  /// One document's upload: `key` is the requirement key; `vehicle_id` set
  /// for a vehicle's paperwork.
  uploadDocument,

  /// Menu › Documents.
  openDocuments,

  /// Add Car Details / Vehicles.
  addVehicle,

  /// The profile photo step.
  profilePhoto,

  /// The legal agreements step.
  legalAgreements,

  /// The bank details sheet.
  bankDetails;

  /// The wire name, e.g. `upload_document`.
  String get wire => switch (this) {
    uploadDocument => 'upload_document',
    openDocuments => 'open_documents',
    addVehicle => 'add_vehicle',
    profilePhoto => 'profile_photo',
    legalAgreements => 'legal_agreements',
    bankDetails => 'bank_details',
  };

  /// Null for a type this app doesn't know (a newer server).
  static StaffActionType? parse(Object? raw) {
    final s = raw?.toString().trim().toLowerCase() ?? '';
    for (final t in values) {
      if (t.wire == s) return t;
    }
    return null;
  }
}

/// The button of a staff message: `{type, key, vehicle_id, label}`.
@immutable
class StaffMessageAction {
  const StaffMessageAction({
    required this.type,
    required this.label,
    this.key,
    this.vehicleId,
  });

  final StaffActionType type;
  final String label;

  /// The requirement key ([StaffActionType.uploadDocument]).
  final String? key;

  /// Set for a vehicle's document.
  final String? vehicleId;

  static String defaultLabel(StaffActionType t) => switch (t) {
    StaffActionType.uploadDocument => 'Upload document',
    StaffActionType.openDocuments => 'Open Documents',
    StaffActionType.addVehicle => 'Add vehicle',
    StaffActionType.profilePhoto => 'Add profile photo',
    StaffActionType.legalAgreements => 'Legal Agreements',
    StaffActionType.bankDetails => 'Bank details',
  };

  /// Null when there is no action, or one this app can't open. An
  /// unknown type with a label still opens Documents (the safe fallback).
  static StaffMessageAction? parse(Object? raw) {
    if (raw is! Map) return null;
    String? str(String k) {
      final v = raw[k]?.toString().trim();
      return (v == null || v.isEmpty || v == 'null') ? null : v;
    }

    final label = str('label');
    var type = StaffActionType.parse(raw['type']);
    if (type == null) {
      if (label == null) return null;
      type = StaffActionType.openDocuments;
    }
    final key = str('key');
    // An upload without a key can only open the Documents list.
    if (type == StaffActionType.uploadDocument && key == null) {
      type = StaffActionType.openDocuments;
    }
    return StaffMessageAction(
      type: type,
      label: label ?? defaultLabel(type),
      key: key,
      vehicleId: str('vehicle_id'),
    );
  }
}

/// One message from Riden staff to this driver
/// (`GET /drivers/me/staff-messages` item).
@immutable
class StaffMessage {
  const StaffMessage({
    required this.id,
    required this.title,
    required this.body,
    this.action,
    this.createdAt,
  });

  final String id;
  final String title;
  final String body;
  final StaffMessageAction? action;
  final DateTime? createdAt;

  static const defaultTitle = 'Action needed';

  /// Null for an item without an id or a body.
  static StaffMessage? parse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    final body = raw['body']?.toString().trim() ?? '';
    if (id.isEmpty || body.isEmpty) return null;
    final title = raw['title']?.toString().trim() ?? '';
    return StaffMessage(
      id: id,
      title: title.isEmpty ? defaultTitle : title,
      body: body,
      action: StaffMessageAction.parse(raw['action']),
      createdAt: DateTime.tryParse(raw['created_at']?.toString() ?? ''),
    );
  }

  /// `{items: [...]}` (or a bare list) → the messages, oldest first. Null
  /// when the body isn't a list of messages at all.
  static List<StaffMessage>? parseList(Object? body) {
    final raw = body is Map ? body['items'] : body;
    if (raw is! List) return null;
    // The server sends them oldest first: kept in that order.
    return <StaffMessage>[for (final r in raw) ?parse(r)];
  }
}

/// What the driver did with the pop-up (`result` of the ack).
enum StaffAck {
  shown,
  later,
  action,
  reply;

  String get wire => name;
}
