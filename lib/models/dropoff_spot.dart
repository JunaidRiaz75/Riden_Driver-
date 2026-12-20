import 'dart:convert';

import 'package:riden_driver_app/models/pickup_spot.dart';

/// The drop-off curb at an airport or another busy venue: the server moves
/// the ride's drop-off point onto it (`dropoff_lat` / `dropoff_lng` already
/// ARE the curb) and names it here, e.g. "Departures · Level 2".
///
/// Every field is optional: an older server, or a drop-off that is not at a
/// venue, sends none of them, and then [hasAny] is false and the screens look
/// exactly as before.
class DropoffSpot {
  const DropoffSpot({
    this.venueName,
    this.spotName,
    this.spotLevel,
    this.spotInstructions,
  });

  static const DropoffSpot none = DropoffSpot();

  /// e.g. "Vancouver International Airport".
  final String? venueName;

  /// e.g. "Departures".
  final String? spotName;

  /// e.g. "Level 2".
  final String? spotLevel;

  /// How to find the curb (ops-written).
  final String? spotInstructions;

  /// Flat ride JSON (ride view, scheduled rows) and the `ride_route_updated`
  /// socket frame: `dropoff_venue_name`, `dropoff_spot_name`,
  /// `dropoff_spot_level`, `dropoff_spot_instructions`.
  factory DropoffSpot.fromRideJson(Map<dynamic, dynamic> json) => DropoffSpot(
    venueName: PickupSpot.text(json['dropoff_venue_name']),
    spotName: PickupSpot.text(json['dropoff_spot_name']),
    spotLevel: PickupSpot.text(json['dropoff_spot_level']),
    spotInstructions: PickupSpot.text(json['dropoff_spot_instructions']),
  );

  /// The `ride_offer` / `ride_offer_updated` payload's `dropoff` object
  /// (`{…, venue_name, spot_name, spot_level, spot_instructions}`), which a
  /// push may carry as a JSON string.
  factory DropoffSpot.fromOfferDropoff(Object? dropoff) {
    Object? raw = dropoff;
    if (raw is String && raw.trim().startsWith('{')) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        raw = null;
      }
    }
    final m = raw is Map ? raw : const {};
    return DropoffSpot(
      venueName: PickupSpot.text(m['venue_name']),
      spotName: PickupSpot.text(m['spot_name']),
      spotLevel: PickupSpot.text(m['spot_level']),
      spotInstructions: PickupSpot.text(m['spot_instructions']),
    );
  }

  /// True when a frame carries any of the four keys, even as null: a newer
  /// server saying "this drop-off is (no longer) at a venue".
  static bool rideJsonHasKeys(Map<dynamic, dynamic> json) =>
      json.containsKey('dropoff_venue_name') ||
      json.containsKey('dropoff_spot_name') ||
      json.containsKey('dropoff_spot_level') ||
      json.containsKey('dropoff_spot_instructions');

  bool get hasAny =>
      venueName != null ||
      spotName != null ||
      spotLevel != null ||
      spotInstructions != null;

  /// "Departures · Level 2" (either part alone when the other is absent).
  String? get spotLine {
    final parts = [?spotName, ?spotLevel];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// "Drop-off: Departures · Level 2"; the venue's name when no curb is
  /// named; null when nothing is known.
  String? get label {
    final what = spotLine ?? venueName;
    return what == null ? null : 'Drop-off: $what';
  }

  /// This spot, or [other] when this one has none.
  DropoffSpot withFallback(DropoffSpot other) => hasAny ? this : other;

  @override
  bool operator ==(Object other) =>
      other is DropoffSpot &&
      other.venueName == venueName &&
      other.spotName == spotName &&
      other.spotLevel == spotLevel &&
      other.spotInstructions == spotInstructions;

  @override
  int get hashCode =>
      Object.hash(venueName, spotName, spotLevel, spotInstructions);
}
