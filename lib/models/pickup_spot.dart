import 'dart:convert';

/// How the rider picked the exact pickup point (`kind` / `pickup_kind`).
enum PickupKind {
  street('street'),
  backLane('back_lane'),
  entrance('entrance'),
  pin('pin'),
  gps('gps'),
  search('search'),

  /// A named pickup spot at an airport / busy venue (Part 2).
  spot('spot'),

  /// The rider accepted the driver's "meet here instead" (Part D).
  moved('moved');

  const PickupKind(this.wire);
  final String wire;

  /// The kind for a wire value; null for an absent or unknown one.
  static PickupKind? parse(Object? v) {
    final s = PickupSpot.text(v)?.toLowerCase();
    if (s == null) return null;
    for (final k in values) {
      if (k.wire == s) return k;
    }
    return null;
  }
}

/// The rider's precise pickup: the place they confirmed on the curb, which
/// side of the block (front street or back lane) and their note for the
/// driver, plus [driverNote] ("Booking for: Sam (+1…)"). At an airport or
/// another busy venue it also names the venue and the pickup spot there
/// ([venueName], [spotName], [spotLevel], [spotInstructions]).
///
/// Every field is optional: an older server sends none of them, and then
/// [hasAny] is false and the screens look exactly as before. The point
/// itself is the ride's `pickup_lat` / `pickup_lng` (navigation already
/// targets it); this only describes it.
class PickupSpot {
  const PickupSpot({
    this.placeName,
    this.road,
    this.kind,
    this.note,
    this.driverNote,
    this.venueName,
    this.spotName,
    this.spotLevel,
    this.spotInstructions,
  });

  static const PickupSpot none = PickupSpot();

  /// `place_name`: e.g. "Polo Park – Door 3".
  final String? placeName;

  /// `road`: the street the car should stop on, e.g. "Portage Ave".
  final String? road;
  final PickupKind? kind;

  /// The rider's own note for this pickup.
  final String? note;

  /// `driver_note`: who the ride was booked for, when someone else booked.
  final String? driverNote;

  /// `venue_name`: e.g. "Winnipeg Richardson International Airport".
  final String? venueName;

  /// `spot_name`: the pickup spot at the venue, e.g. "Rideshare zone".
  final String? spotName;

  /// `spot_level`: e.g. "Level 2".
  final String? spotLevel;

  /// `spot_instructions`: how to find the spot (ops-written).
  final String? spotInstructions;

  /// Flat ride / booking JSON: `pickup_place_name`, `pickup_road`,
  /// `pickup_kind`, `pickup_note`, `driver_note` and the venue spot's
  /// `pickup_venue_name`, `pickup_spot_name`, `pickup_spot_level`,
  /// `pickup_spot_instructions`.
  factory PickupSpot.fromRideJson(Map<String, dynamic> json) => PickupSpot(
    placeName: text(json['pickup_place_name']),
    road: text(json['pickup_road']),
    kind: PickupKind.parse(json['pickup_kind']),
    note: text(json['pickup_note']),
    driverNote: text(json['driver_note']),
    venueName: text(json['pickup_venue_name']),
    spotName: text(json['pickup_spot_name']),
    spotLevel: text(json['pickup_spot_level']),
    spotInstructions: text(json['pickup_spot_instructions']),
  );

  /// The `ride_offer` payload's `pickup` object (`{lat, lng, address,
  /// place_name, road, kind, note, venue_name, spot_name, spot_level,
  /// spot_instructions}`), which a push may carry as a JSON
  /// string, plus the payload's own [driverNote] when it has one.
  factory PickupSpot.fromOfferPickup(Object? pickup, {Object? driverNote}) {
    Object? raw = pickup;
    if (raw is String && raw.trim().startsWith('{')) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        raw = null;
      }
    }
    final m = raw is Map ? raw : const {};
    return PickupSpot(
      placeName: text(m['place_name']),
      road: text(m['road']),
      kind: PickupKind.parse(m['kind']),
      note: text(m['note']),
      driverNote: text(driverNote),
      venueName: text(m['venue_name']),
      spotName: text(m['spot_name']),
      spotLevel: text(m['spot_level']),
      spotInstructions: text(m['spot_instructions']),
    );
  }

  /// Any of the place fields (name, road, kind, note, venue spot).
  bool get hasPlace =>
      placeName != null ||
      road != null ||
      kind != null ||
      note != null ||
      venueName != null ||
      spotName != null ||
      spotLevel != null ||
      spotInstructions != null;

  bool get hasAny => hasPlace || driverNote != null;

  /// The rider chose a car-safe back lane rather than a venue spot.
  bool get isBackLane => kind == PickupKind.backLane && !isSpot;

  /// A named pickup spot at a venue (kind `spot`, or a spot name sent).
  bool get isSpot => kind == PickupKind.spot || spotName != null;

  /// The pickup title: the venue's name, else the rider's place name.
  String? get title => venueName ?? placeName;

  /// "Rideshare zone · Level 2": the spot name and level (either part
  /// alone when the other is absent).
  String? get spotLine {
    final parts = [?spotName, ?spotLevel];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// The road to show in subdued text: absent when it would only repeat
  /// the "Back lane" chip or the spot's name.
  String? get roadLine {
    final r = road;
    if (r == null) return null;
    final lower = r.toLowerCase();
    if (lower == 'back lane' || lower == spotName?.toLowerCase()) return null;
    return r;
  }

  /// This spot, with [other]'s place fields when this one has none, and
  /// [other]'s driver note when this one has none. A payload that carries
  /// any place field is the whole truth about the place.
  PickupSpot withFallback(PickupSpot other) {
    final place = hasPlace ? this : other;
    return PickupSpot(
      placeName: place.placeName,
      road: place.road,
      kind: place.kind,
      note: place.note,
      driverNote: driverNote ?? other.driverNote,
      venueName: place.venueName,
      spotName: place.spotName,
      spotLevel: place.spotLevel,
      spotInstructions: place.spotInstructions,
    );
  }

  /// The place fields (venue spot included) dropped (the pickup point
  /// moved), the driver note
  /// kept.
  PickupSpot withoutPlace() => PickupSpot(driverNote: driverNote);

  /// Trimmed text; null for absent, empty or "null".
  static String? text(Object? v) {
    if (v == null || v is Map || v is List) return null;
    final s = v.toString().trim();
    return s.isEmpty || s.toLowerCase() == 'null' ? null : s;
  }
}
