import 'package:riden_driver_app/Config/vehicle_data.dart';

/// The facts a driver gives about a car. Drivers never pick a class: Riden
/// assigns the body tag from these facts (the server's tag rules), and only
/// Riden can make a car economy-only, premium, premium SUV or black badge.

/// Body types the add/edit forms offer: API value → label.
const Map<String, String> kVehicleBodyTypes = {
  'compact': 'Compact car (e.g. Corolla, Civic)',
  'hatchback': 'Hatchback',
  'sedan': 'Sedan, mid/full-size (e.g. Camry, Accord)',
  'suv': 'SUV',
  'minivan': 'Minivan',
  'van': 'Van',
  'pickup': 'Pickup',
};

/// Powertrains the forms offer: API value → label.
const Map<String, String> kVehiclePowertrains = {
  'gas': 'Gas',
  'hybrid': 'Hybrid',
  'plug_in_hybrid': 'Plug-in hybrid',
  'electric': 'Electric',
};

/// Seat counts the forms offer (passengers).
const List<String> kVehicleSeatOptions = ['2', '3', '4', '5', '6', '7', '8'];

class VehicleFacts {
  const VehicleFacts({
    required this.bodyType,
    required this.seats,
    required this.wheelchairAccessible,
    required this.powertrain,
  });

  final String bodyType; // one of [kVehicleBodyTypes]
  final int seats;
  final bool wheelchairAccessible;
  final String powertrain; // one of [kVehiclePowertrains]

  /// The fact fields of a create body.
  Map<String, dynamic> toJson() => {
        'body_type': bodyType,
        // Older servers require vehicle_type (no compact / minivan there).
        'vehicle_type': legacyVehicleTypeFor(bodyType),
        'seating_capacity': seats,
        'wheelchair_accessible': wheelchairAccessible,
        'powertrain': powertrain,
      };

  /// What to send as `category` to an older server that still requires
  /// one — what the tag rules imply from the facts. Never premium.
  String get legacyCategory =>
      legacyCategoryFor(bodyType, seats, wheelchairAccessible);
}

/// body_type → the older API's `vehicle_type` enum
/// (sedan | hatchback | suv | van | pickup | minibus).
String legacyVehicleTypeFor(String bodyType) {
  switch (bodyType) {
    case 'compact':
      return 'sedan';
    case 'minivan':
      return 'van';
    case 'hatchback':
    case 'suv':
    case 'van':
    case 'pickup':
    case 'sedan':
      return bodyType;
  }
  return 'sedan';
}

/// The category an older server is sent when it still requires one:
/// wheelchair → handicap; minivan/van with 6+ seats → van; compact /
/// hatchback → economy; everything else → standard.
String legacyCategoryFor(String bodyType, int? seats, bool wheelchair) {
  if (wheelchair) return 'handicap';
  if ((bodyType == 'minivan' || bodyType == 'van') && (seats ?? 0) >= 6) {
    return 'van';
  }
  if (bodyType == 'compact' || bodyType == 'hatchback') return 'economy';
  if (bodyType == 'suv') return 'suv';
  return 'standard';
}

/// The make at the start of a free-text "Make Model" (e.g. "Toyota Camry"
/// → "Toyota"), when it is a known make; '' otherwise.
String makeFromModelText(String text) {
  final t = text.trim().toLowerCase();
  String best = '';
  for (final make in VehicleData.makes) {
    final m = make.toLowerCase();
    if ((t == m || t.startsWith('$m ')) && make.length > best.length) {
      best = make;
    }
  }
  return best;
}

/// Did a failed create fail only because this (older) server still
/// requires `category`? FastAPI 422 with a `loc` naming category.
bool serverWantsCategory(int status, String body) {
  if (status != 422) return false;
  return RegExp(r'"loc"\s*:\s*\[[^\]]*"category"').hasMatch(body);
}
