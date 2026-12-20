import 'package:flutter/material.dart';

/// Registry colour → hex. Mirrors COLOR_HEX_MAP in the backend's
/// vehicle_display_service.py — keep the two in sync.
const Map<String, String> kVehicleColourHex = {
  'white': '#F0F0F0',
  'silver': '#B8B8B8',
  'grey': '#707070',
  'black': '#1C1C1E',
  'red': '#C0392B',
  'blue': '#1A3A8A',
  'dark_blue': '#0D1F4E',
  'green': '#27AE60',
  'yellow': '#F1C40F',
  'orange': '#E67E22',
  'brown': '#6B4423',
  'gold': '#B8860B',
  'tan': '#C19A6B',
  'burgundy': '#7B0B2B',
  'purple': '#6C3483',
  'beige': '#C8B89A',
};

const Map<String, String> _colourSynonyms = {
  'navy': 'dark_blue',
  'maroon': 'burgundy',
  'wine': 'burgundy',
  'charcoal': 'grey',
  'gray': 'grey',
  'cream': 'beige',
  'bronze': 'brown',
  'champagne': 'gold',
  'lime': 'green',
  'teal': 'green',
  'pink': 'purple',
  'violet': 'purple',
  'pearl': 'white',
};

/// Best-effort registry colour for a free-text colour ("Metallic Gold",
/// "Dark Blue", "Navy"). Same rules as the backend's color_name_from_text.
String resolveVehicleColourName(String? text) =>
    tryResolveVehicleColourName(text) ?? 'grey';

/// Same matching as [resolveVehicleColourName], but null when the text
/// matches no registry colour (so callers can show what the driver typed
/// instead of a wrong "grey").
String? tryResolveVehicleColourName(String? text) {
  final t = (text ?? '').trim().toLowerCase().replaceAll('-', ' ');
  if (t.isEmpty) return null;
  final key = t.replaceAll(' ', '_');
  if (kVehicleColourHex.containsKey(key)) return key;
  for (final w in t.split(RegExp(r'\s+'))) {
    if (kVehicleColourHex.containsKey(w)) return w;
    if (_colourSynonyms.containsKey(w)) return _colourSynonyms[w]!;
  }
  if (t.contains('dark blue') || t.contains('darkblue')) return 'dark_blue';
  // Typo tolerance for free text ("blac6", "whit", "silvr"): a word that
  // starts with the first four letters of a registry colour.
  for (final w in t.split(RegExp(r'\s+'))) {
    if (w.length < 4) continue;
    for (final name in kVehicleColourHex.keys) {
      // "red" / "tan" are shorter than 4 letters: compare their whole name.
      final prefix = name.substring(0, name.length < 4 ? name.length : 4);
      if (name.startsWith(w.substring(0, 4)) || w.startsWith(prefix)) {
        return name;
      }
    }
  }
  return null;
}

/// Fleet vocabulary (VehicleType / ride-tier names) → silhouette body style.
String bodyStyleForVehicleType(String? vehicleType, {String? modelText}) {
  final s = (vehicleType ?? '').trim().toLowerCase();
  const map = {
    'sedan': 'sedan',
    'hatchback': 'hatchback',
    'suv': 'suv',
    'van': 'van',
    'minibus': 'van',
    'pickup': 'truck',
    'truck': 'truck',
    'coupe': 'coupe',
  };
  if (map.containsKey(s)) return map[s]!;
  final m = (modelText ?? '').toLowerCase();
  for (final probe in const [
    'coupe',
    'hatch',
    'pickup',
    'truck',
    'suv',
    'van',
  ]) {
    if (s.contains(probe) || m.contains(probe)) {
      if (probe == 'hatch') return 'hatchback';
      if (probe == 'pickup') return 'truck';
      return probe;
    }
  }
  return 'sedan';
}

/// Relative upload paths ("/uploads/…") need the API origin in front.
String? absolutizeUploadUrl(String? url, String? apiRoot) {
  if (url == null) return null;
  final u = url.trim();
  if (u.isEmpty || u == 'null') return null;
  if (u.startsWith('http://') || u.startsWith('https://')) return u;
  if (apiRoot == null || apiRoot.isEmpty) return u;
  final root = apiRoot.endsWith('/')
      ? apiRoot.substring(0, apiRoot.length - 1)
      : apiRoot;
  return u.startsWith('/') ? '$root$u' : '$root/$u';
}

class VehicleProfile {
  final String driverId;
  final String cityId; // e.g. "winnipeg_mb_ca"
  final String make;
  final String model;
  final int year;
  final String colorName;
  final String colorHex;
  final String bodyStyle;
  final String licensePlate;
  final String svgAssetPath;

  /// Imagery, in display priority (same order as backend + console):
  ///   photoUrl   – the driver's own photo of the car, admin-approved
  ///   imageUrl   – catalogue render of the exact make/model/year/colour
  ///   silhouette – colour-tinted front-view SVG (always available)
  final String? photoUrl;
  final String? imageUrl;
  final String imageSource; // photo | catalogue | silhouette

  const VehicleProfile({
    required this.driverId,
    required this.cityId,
    required this.make,
    required this.model,
    required this.year,
    required this.colorName,
    required this.colorHex,
    required this.bodyStyle,
    required this.licensePlate,
    required this.svgAssetPath,
    this.photoUrl,
    this.imageUrl,
    this.imageSource = 'silhouette',
  });

  /// Parses the vehicle_profile sub-map from the Firestore drivers/{id} document.
  factory VehicleProfile.fromFirestore(
    String driverId,
    Map<String, dynamic> data, {
    String? apiRoot,
  }) {
    final vp = (data['vehicle_profile'] as Map<String, dynamic>?) ?? data;
    return VehicleProfile(
      driverId: driverId,
      cityId: data['city_id']?.toString() ?? '',
      make: vp['make']?.toString() ?? '',
      model: vp['model']?.toString() ?? '',
      year: (vp['year'] as num?)?.toInt() ?? 0,
      colorName: vp['color_name']?.toString() ?? 'grey',
      colorHex: vp['color_hex']?.toString() ?? '#707070',
      bodyStyle: vp['body_style']?.toString() ?? 'sedan',
      licensePlate: vp['license_plate']?.toString() ?? '—',
      svgAssetPath:
          vp['svg_asset_path']?.toString() ?? 'assets/vehicles/sedan_base.svg',
      photoUrl: absolutizeUploadUrl(vp['photo_url']?.toString(), apiRoot),
      imageUrl: absolutizeUploadUrl(vp['image_url']?.toString(), apiRoot),
      imageSource: vp['image_source']?.toString() ?? 'silhouette',
    );
  }

  /// REST / JSON fallback constructor (Map<dynamic,dynamic> safe).
  factory VehicleProfile.fromJson(
    Map<dynamic, dynamic> json, {
    String? apiRoot,
  }) {
    return VehicleProfile(
      driverId: json['driver_id']?.toString() ?? '',
      cityId: json['city_id']?.toString() ?? '',
      make: json['make']?.toString() ?? '',
      model: json['model']?.toString() ?? '',
      year: int.tryParse(json['year']?.toString() ?? '0') ?? 0,
      colorName: json['color_name']?.toString() ?? 'grey',
      colorHex: json['color_hex']?.toString() ?? '#707070',
      bodyStyle: json['body_style']?.toString() ?? 'sedan',
      licensePlate: json['license_plate']?.toString() ?? '—',
      svgAssetPath:
          json['svg_asset_path']?.toString() ??
          'assets/vehicles/sedan_base.svg',
      photoUrl: absolutizeUploadUrl(json['photo_url']?.toString(), apiRoot),
      imageUrl: absolutizeUploadUrl(json['image_url']?.toString(), apiRoot),
      imageSource: json['image_source']?.toString() ?? 'silhouette',
    );
  }

  /// Derives a profile straight from the fleet record every driver already
  /// has (free-text model / colour, vehicle_type, plate) — what the driver
  /// app shows in Vehicle Settings and the rider app falls back to when
  /// neither Firestore nor the REST profile answers.
  factory VehicleProfile.fromFleet({
    required String model,
    String? colour,
    String? vehicleType,
    String? plate,
    int? year,
    String? photoUrl,
    String? imageUrl,
    String driverId = '',
    String? apiRoot,
  }) {
    final words = model
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final make = words.length > 1 ? words.first : '';
    final rest = words.length > 1 ? words.sublist(1).join(' ') : model.trim();
    final colourName = resolveVehicleColourName(colour);
    final body = bodyStyleForVehicleType(vehicleType, modelText: model);
    final photo = absolutizeUploadUrl(photoUrl, apiRoot);
    final image = absolutizeUploadUrl(imageUrl, apiRoot);
    return VehicleProfile(
      driverId: driverId,
      cityId: '',
      make: make,
      model: rest,
      year: year ?? 0,
      colorName: colourName,
      colorHex: kVehicleColourHex[colourName] ?? '#707070',
      bodyStyle: body,
      licensePlate: (plate ?? '').trim().isEmpty
          ? '—'
          : plate!.trim().toUpperCase(),
      svgAssetPath: 'assets/vehicles/${body}_base.svg',
      photoUrl: photo,
      imageUrl: image,
      imageSource: photo != null
          ? 'photo'
          : (image != null ? 'catalogue' : 'silhouette'),
    );
  }

  VehicleProfile copyWith({
    String? photoUrl,
    String? imageUrl,
    String? imageSource,
    String? licensePlate,
  }) => VehicleProfile(
    driverId: driverId,
    cityId: cityId,
    make: make,
    model: model,
    year: year,
    colorName: colorName,
    colorHex: colorHex,
    bodyStyle: bodyStyle,
    licensePlate: licensePlate ?? this.licensePlate,
    svgAssetPath: svgAssetPath,
    photoUrl: photoUrl ?? this.photoUrl,
    imageUrl: imageUrl ?? this.imageUrl,
    imageSource: imageSource ?? this.imageSource,
  );

  Color get vehicleColor {
    try {
      final raw = colorHex.replaceAll('#', '');
      final padded = raw.length == 6 ? 'FF$raw' : raw;
      return Color(int.parse(padded, radix: 16));
    } catch (_) {
      return const Color(0xFF707070);
    }
  }

  /// The best real picture we have — null means "draw the silhouette".
  String? get bestImageUrl {
    if (photoUrl != null && photoUrl!.trim().isNotEmpty) return photoUrl;
    if (imageUrl != null && imageUrl!.trim().isNotEmpty) return imageUrl;
    return null;
  }

  bool get hasRealPhoto => photoUrl != null && photoUrl!.trim().isNotEmpty;

  String get displayName {
    final parts = <String>[
      if (year > 0) '$year',
      if (make.trim().isNotEmpty && make != '—') make.trim(),
      if (model.trim().isNotEmpty && model != '—') model.trim(),
    ];
    return parts.isEmpty ? 'Vehicle' : parts.join(' ');
  }

  String get colorLabel => colorName
      .replaceAll('_', ' ')
      .split(' ')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}
