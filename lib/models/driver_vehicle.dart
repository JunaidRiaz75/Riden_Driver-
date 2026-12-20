import 'package:riden_driver_app/models/vehicle_facts.dart';
import 'package:riden_driver_app/utils/api_error.dart';

/// One car in the driver's garage.
///
/// Built from either an item of GET /driver/vehicle/all (the garage list:
/// id, model, plate_number, color, category, is_primary, is_active,
/// verification_status — no year, seats or body type) or the full record
/// GET /driver/vehicle and PUT /driver/vehicle/{id} return. Fields the
/// source didn't carry stay null, so an edit never sends a guessed value.
class DriverVehicle {
  const DriverVehicle({
    required this.id,
    required this.model,
    required this.plate,
    required this.color,
    required this.category,
    this.vehicleType,
    this.manufacturingYear,
    this.seatingCapacity,
    this.isPrimary = false,
    this.isActive = false,
    this.isPreferred = false,
    this.verificationStatus = '',
    this.bodyTag = '',
    this.bodyTagDisplay = '',
    this.canMakePrimary,
    this.cannotMakePrimaryReason = '',
    this.make = '',
    this.bodyType,
    this.wheelchairAccessible,
    this.powertrain = '',
    this.isElectric = false,
    this.bodyTagReview = '',
    this.ageEligible,
    this.ageBlockMessage = '',
    this.factsSupported = false,
  });

  final String id;
  final String model;
  final String plate;
  final String color;
  // Stored value, any of the 7 the API accepts: standard | suv | van |
  // premium | handicap, plus the legacy aliases economy (= standard) and
  // luxury (= premium) on older records.
  final String category;
  final String? vehicleType; // sedan | hatchback | suv | van | pickup | minibus
  final int? manufacturingYear;
  final int? seatingCapacity;
  final bool isPrimary;
  final bool isActive;
  // The driver's personal "Primary Car" pick — cosmetic only, independent of
  // isPrimary (which drives ride dispatch). Only one vehicle has this true.
  final bool isPreferred;
  final String verificationStatus; // pending | under_review | approved | rejected | suspended
  // Body-style tag (the dispatch class): economy | standard | suv | van_xl |
  // premium | premium_suv | black_badge | wheelchair. Empty on an older
  // server that predates tags — the UI then shows [category] as before.
  final String bodyTag;
  // The server's own name for [bodyTag] ("Van / XL", ...), or ''.
  final String bodyTagDisplay;
  // The server's can_make_primary verdict; null when it didn't say (older
  // server), in which case approval decides.
  final bool? canMakePrimary;
  // Why this car can't be the active one, in the server's words, or ''.
  final String cannotMakePrimaryReason;
  // Driver-entered facts (newer server; see models/vehicle_facts.dart).
  final String make;
  final String? bodyType; // compact | hatchback | sedan | suv | minivan | van | pickup
  final bool? wheelchairAccessible;
  final String powertrain; // gas | hybrid | plug_in_hybrid | electric | unknown | ''
  final bool isElectric;
  // "pending" while Riden reviews the assigned tag (wheelchair, premium
  // candidate), else '' / "approved".
  final String bodyTagReview;
  // The market's vehicle-age verdict; null when the server didn't say.
  final bool? ageEligible;
  // Why the car is too old, in the server's words (age_block.message), or ''.
  final String ageBlockMessage;
  // The server knows the fact fields (sent body_type / powertrain back), so
  // it assigns the tag itself and needs no derived category.
  final bool factsSupported;

  static String _str(dynamic v) {
    final s = v?.toString().trim() ?? '';
    return s == 'null' ? '' : s;
  }

  static int? _int(dynamic v) {
    if (v is num) return v.toInt();
    return int.tryParse(_str(v));
  }

  factory DriverVehicle.fromJson(Map<String, dynamic> j) {
    final type = _str(j['vehicle_type']);
    return DriverVehicle(
      id: _str(j['id'] ?? j['_id'] ?? j['vehicle_id']),
      model: _str(j['model']),
      plate: _str(j['plate_number'] ?? j['license_plate']),
      color: _str(j['color']),
      category: _str(j['category']).toLowerCase(),
      vehicleType: type.isEmpty ? null : type.toLowerCase(),
      manufacturingYear: _int(j['manufacturing_year']),
      seatingCapacity: _int(j['seating_capacity']),
      isPrimary: j['is_primary'] == true,
      // GET /driver/vehicle has no is_primary; older backends omit
      // is_active too — read a missing flag as "not active" here, the
      // controller keeps its own legacy default for the single card.
      isActive: j['is_active'] == true,
      isPreferred: j['is_preferred'] == true,
      verificationStatus: _str(j['verification_status']).toLowerCase(),
      bodyTag: _str(j['body_tag']).toLowerCase(),
      bodyTagDisplay: _str(j['body_tag_display']),
      canMakePrimary: _canMakePrimary(j['can_make_primary']),
      cannotMakePrimaryReason: _makePrimaryReason(j),
      make: _str(j['make']),
      bodyType: _str(j['body_type']).isEmpty
          ? null
          : _str(j['body_type']).toLowerCase(),
      wheelchairAccessible: j['wheelchair_accessible'] is bool
          ? j['wheelchair_accessible'] as bool
          : null,
      powertrain: _str(j['powertrain']).toLowerCase(),
      isElectric: j['is_electric'] == true ||
          _str(j['powertrain']).toLowerCase() == 'electric',
      bodyTagReview: _str(j['body_tag_review']).toLowerCase(),
      ageEligible: j['age_eligible'] is bool ? j['age_eligible'] as bool : null,
      ageBlockMessage: _ageBlockMessage(j['age_block']),
      factsSupported: j.containsKey('body_type') || j.containsKey('powertrain'),
    );
  }

  static String _ageBlockMessage(dynamic v) {
    if (v is Map) return _str(v['message']);
    if (v is String) return _str(v);
    return '';
  }

  /// Riden is still reviewing the tag it assigned.
  bool get tagUnderReview => bodyTagReview == 'pending';

  static bool? _canMakePrimary(dynamic v) {
    if (v is bool) return v;
    if (v is Map) {
      final a = v['allowed'] ?? v['ok'] ?? v['value'];
      if (a is bool) return a;
    }
    return null;
  }

  /// The driver-facing reason a car can't be active: the server's
  /// can_make_primary_message. can_make_primary_reason is a machine code
  /// (VEHICLE_NOT_APPROVED, ...) and is only shown if it reads as prose.
  static String _makePrimaryReason(Map<String, dynamic> j) {
    final c = j['can_make_primary'];
    if (c is Map) {
      final r = _str(c['message'] ?? c['reason']);
      if (r.isNotEmpty && !_isCode(r)) return r;
    }
    final m = _str(j['can_make_primary_message']);
    if (m.isNotEmpty) return m;
    final r = _str(j['can_make_primary_reason'] ??
        j['make_primary_reason'] ??
        j['cannot_make_primary_reason']);
    return _isCode(r) ? '' : r;
  }

  static bool _isCode(String s) => RegExp(r'^[A-Z0-9_]+$').hasMatch(s);

  /// GET /driver/vehicle/all → `{items: [...]}`, primary/active first.
  static List<DriverVehicle> listFromGarage(dynamic body) {
    final items = body is Map ? body['items'] : body;
    if (items is! List) return const [];
    return items
        .whereType<Map>()
        .map((e) => DriverVehicle.fromJson(Map<String, dynamic>.from(e)))
        .where((v) => v.id.isNotEmpty)
        .toList();
  }

  bool get isApproved => verificationStatus == 'approved';

  /// What the car is tagged as, for the garage and the menu card: the
  /// server's display name, else the tag's known name, else (older server
  /// without tags) today's category text.
  String get tagLabel {
    if (bodyTagDisplay.isNotEmpty) return bodyTagDisplay;
    final t = bodyTagDisplayName(bodyTag);
    if (t != null) return t;
    return vehicleCategoryDisplayName(category) ?? '';
  }

  /// Can the driver pick this car as the active one? The server's verdict
  /// when it gave one; otherwise only an approved car (the server refuses
  /// the rest with 409 VEHICLE_NOT_APPROVED).
  bool get selectableAsActive => canMakePrimary ?? isApproved;

  /// Why the active-vehicle choice is disabled for this car, or '' when it
  /// isn't.
  String get notSelectableReason {
    if (selectableAsActive) return '';
    if (cannotMakePrimaryReason.isNotEmpty) return cannotMakePrimaryReason;
    return 'Only an approved vehicle can be your active vehicle.';
  }

  /// Short review-state label for the garage rows; empty once approved.
  String get verificationLabel {
    switch (verificationStatus) {
      case 'approved':
        return '';
      case 'rejected':
        return 'Not approved';
      case 'under_review':
        return 'Under review';
      case 'pending':
        return 'Awaiting approval';
      case 'suspended':
        return 'Suspended';
      default:
        return verificationStatus.isEmpty ? '' : verificationStatus;
    }
  }
}

/// The canonical class for a stored or derived category: the legacy aliases
/// map onto their canonical class (economy → standard, luxury → premium);
/// everything else is returned lower-cased.
String canonicalVehicleCategory(String category) {
  final c = category.trim().toLowerCase();
  switch (c) {
    case 'economy':
      return 'standard';
    case 'luxury':
      return 'premium';
  }
  return c;
}

/// What a rider-facing class is called (the API's `vehicle_class.DISPLAY_NAMES`),
/// legacy aliases included: `economy` → "Standard". An unknown class is
/// title-cased; empty or null gives null.
String? vehicleCategoryDisplayName(String? category) {
  final raw = category?.trim() ?? '';
  if (raw.isEmpty || raw == 'null') return null;
  switch (canonicalVehicleCategory(raw)) {
    case 'standard':
      return 'Standard';
    case 'suv':
      return 'SUV';
    case 'van':
      return 'Van / XL';
    case 'premium':
      return 'Premium';
    case 'handicap':
      return 'Wheelchair accessible';
  }
  return raw
      .split(RegExp(r'[_\s]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}

/// The rider-facing name of a body-style tag (the API's body_tag_display),
/// or null for an empty/unknown tag.
String? bodyTagDisplayName(String? tag) {
  switch (tag?.trim().toLowerCase()) {
    case 'economy':
      return 'Economy';
    case 'standard':
      return 'Standard';
    case 'suv':
      return 'SUV';
    case 'van_xl':
      return 'Van / XL';
    case 'premium':
      return 'Premium';
    case 'premium_suv':
      return 'Premium SUV';
    case 'black_badge':
      return 'Black Badge (chauffeur)';
    case 'wheelchair':
      return 'Wheelchair accessible';
  }
  return null;
}

/// Title + message for a refused make-primary (409 VEHICLE_NOT_APPROVED /
/// GO_OFFLINE_FIRST / RIDE_IN_PROGRESS): the server's message, with a
/// sensible line when it gave none.
({String title, String message}) makePrimaryError(int status, String body) {
  final code = vehicleApiCode(body);
  switch (code) {
    case 'VEHICLE_NOT_APPROVED':
      return (
        title: 'Vehicle not approved',
        message: vehicleApiMessage(
            body, 'Only an approved vehicle can be your active vehicle.'),
      );
    case 'GO_OFFLINE_FIRST':
      return (
        title: 'Go offline first',
        message: vehicleApiMessage(body, 'Go offline to switch vehicles'),
      );
    case 'VEHICLE_TOO_OLD':
      return (
        title: 'Vehicle too old',
        message: vehicleApiMessage(
            body, 'This vehicle is older than your market allows.'),
      );
    case 'RIDE_IN_PROGRESS':
      return (
        title: 'Ride in progress',
        message: vehicleApiMessage(
            body, 'Finish your current ride before switching vehicles.'),
      );
  }
  return (
    title: 'Could not switch vehicle',
    message: vehicleApiMessage(body, 'Could not switch vehicle ($status)'),
  );
}

/// The body type to prefill for a saved car: the server's body_type, else
/// (older record) its vehicle_type when that is one of the form's choices;
/// null leaves the field unset instead of guessing.
String? bodyTypeFor(DriverVehicle v) {
  final b = v.bodyType;
  if (b != null && kVehicleBodyTypes.containsKey(b)) return b;
  switch (v.vehicleType) {
    case 'sedan':
    case 'hatchback':
    case 'suv':
    case 'van':
    case 'pickup':
      return v.vehicleType;
    case 'minibus':
      return 'van';
  }
  return null;
}

/// Is the saved car wheelchair accessible? The server's flag, else (older
/// record) its handicap class / wheelchair tag; null when unknown.
bool? wheelchairFor(DriverVehicle v) {
  if (v.wheelchairAccessible != null) return v.wheelchairAccessible;
  if (v.category == 'handicap' || v.bodyTag == 'wheelchair') return true;
  if (v.category.isNotEmpty || v.bodyTag.isNotEmpty) return false;
  return null;
}

/// The powertrain to prefill, or null when the record has none.
String? powertrainFor(DriverVehicle v) =>
    kVehiclePowertrains.containsKey(v.powertrain) ? v.powertrain : null;

/// The PUT /driver/vehicle/{id} body for an edit: only the fields the
/// driver actually changed, compared with what the form was prefilled with
/// ([bodyTypeFor], [wheelchairFor], [powertrainFor]). Null arguments mean
/// "not set in the form" and are never sent. No class is ever sent to a
/// server that assigns tags itself; an older server (record without the
/// fact fields) is sent the category the tag rules imply, only when that
/// differs from the stored class, so a colour fix never costs approval.
Map<String, dynamic> vehicleEditChanges(
  DriverVehicle original, {
  required String model,
  required String plate,
  required String color,
  String? bodyType,
  bool? wheelchairAccessible,
  String? powertrain,
  int? seatingCapacity,
  int? manufacturingYear,
}) {
  final changes = <String, dynamic>{};
  final m = model.trim();
  final p = plate.trim();
  final c = color.trim();
  if (m.isNotEmpty && m != original.model) {
    changes['model'] = m;
    final make = makeFromModelText(m);
    if (make.isNotEmpty && make != original.make) changes['make'] = make;
  }
  if (p.isNotEmpty && p != original.plate) changes['plate_number'] = p;
  if (c.isNotEmpty && c != original.color) changes['color'] = c;
  var factsChanged = false;
  if (bodyType != null && bodyType != bodyTypeFor(original)) {
    changes['body_type'] = bodyType;
    final type = legacyVehicleTypeFor(bodyType);
    if (type != original.vehicleType) changes['vehicle_type'] = type;
    factsChanged = true;
  }
  if (wheelchairAccessible != null &&
      wheelchairAccessible != wheelchairFor(original)) {
    changes['wheelchair_accessible'] = wheelchairAccessible;
    factsChanged = true;
  }
  if (powertrain != null && powertrain != powertrainFor(original)) {
    changes['powertrain'] = powertrain;
  }
  if (seatingCapacity != null && seatingCapacity != original.seatingCapacity) {
    changes['seating_capacity'] = seatingCapacity;
    factsChanged = true;
  }
  if (manufacturingYear != null &&
      manufacturingYear != original.manufacturingYear) {
    changes['manufacturing_year'] = manufacturingYear;
  }
  if (factsChanged && !original.factsSupported) {
    final body = bodyType ?? bodyTypeFor(original);
    if (body != null) {
      final category = legacyCategoryFor(
        body,
        seatingCapacity ?? original.seatingCapacity,
        wheelchairAccessible ?? wheelchairFor(original) ?? false,
      );
      if (canonicalVehicleCategory(category) !=
          canonicalVehicleCategory(original.category)) {
        changes['category'] = category;
      }
    }
  }
  return changes;
}

/// The machine code in a FastAPI `detail` object (`{code, message}`), or ''.
String vehicleApiCode(String body) => apiErrorCode(body);

/// Title for a refused vehicle save. A 409 is a plate already on another
/// account, the tag being locked by Riden (`VEHICLE_CATEGORY_LOCKED`), or a
/// car older than the market allows (`VEHICLE_TOO_OLD`); the message is
/// always the server's own words ([vehicleApiMessage]).
String vehicleEditErrorTitle(int status, String body) {
  final code = vehicleApiCode(body);
  if (code == 'VEHICLE_TOO_OLD') return 'Vehicle too old';
  if (status != 409) return 'Could not save';
  return code == 'VEHICLE_CATEGORY_LOCKED'
      ? 'Tag set by Riden'
      : 'Plate already registered';
}

/// The server's own words for a failed vehicle call: FastAPI `detail` as a
/// string, `{message}`, or a 422 validation list (first `msg`, without
/// pydantic's "Value error, " prefix). Falls back to [fallback].
String vehicleApiMessage(String body, String fallback) =>
    apiErrorMessage(body, fallback);

/// What the driver is told after saving a car: the tag Riden assigned
/// (body_tag_display), "Under review by Riden" while that tag is reviewed,
/// and the server's own words when the car is too old for the market.
/// [warn] is true when the car can't be driven yet for its age.
({String title, String message, bool warn}) savedVehicleNotice(
    DriverVehicle v) {
  final lines = <String>[];
  final tag = v.tagLabel;
  if (tag.isNotEmpty) lines.add('Tag: $tag');
  if (v.tagUnderReview) lines.add('Under review by Riden');
  final tooOld = v.ageEligible == false || v.ageBlockMessage.isNotEmpty;
  if (tooOld) {
    lines.add(v.ageBlockMessage.isNotEmpty
        ? v.ageBlockMessage
        : 'This vehicle is older than your market allows.');
  }
  return (
    title: tooOld ? 'Vehicle saved — too old to drive' : 'Vehicle saved',
    message: lines.isEmpty
        ? 'Vehicle details saved successfully!'
        : lines.join('\n'),
    warn: tooOld,
  );
}
