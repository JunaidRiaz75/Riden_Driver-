import 'package:riden_driver_app/models/pickup_spot.dart';

/// Why a car may not be able to stop at the rider's pickup pin (the server's
/// stop check: `pickup_hazards` on the ride, in this order).
enum PickupHazard {
  majorRoad('major_road', "it's on a highway or major road"),
  bridgeTunnel('bridge_tunnel', "it's on a bridge or in a tunnel"),
  intersection('intersection', "it's at an intersection"),
  crosswalk('crosswalk', "it's on a crosswalk"),
  busStop('bus_stop', "it's a bus stop"),

  /// No drivable road near the pin (a park, inside a building):
  /// informational only, never shown as a warning.
  noRoad('no_road', null);

  const PickupHazard(this.wire, this.reason);
  final String wire;

  /// The same words the rider app uses; null for [noRoad].
  final String? reason;

  static PickupHazard? parse(Object? v) {
    final s = PickupSpot.text(v)?.toLowerCase();
    if (s == null) return null;
    for (final h in values) {
      if (h.wire == s) return h;
    }
    return null;
  }

  /// Every known code in [raw] (a list), in the server's order; unknown
  /// codes and anything that is not a list are dropped.
  static List<PickupHazard> listFrom(Object? raw) {
    if (raw is! List) return const [];
    final out = <PickupHazard>[];
    for (final v in raw) {
      final h = parse(v);
      if (h != null && !out.contains(h)) out.add(h);
    }
    return List.unmodifiable(out);
  }
}

/// A nearby spot where a car can stop (`pickup_safe_point` /
/// `safe_point`: `{lat, lng, road, distance_m}`).
class PickupSafePoint {
  const PickupSafePoint({
    required this.lat,
    required this.lng,
    this.road,
    required this.distanceM,
  });

  final double lat;
  final double lng;

  /// The street name, "Back lane", or null when the road has no name.
  final String? road;
  final double distanceM;

  /// "Portage Ave · 40 m", or "40 m away" when the road has no name.
  String get label {
    final m = distanceM.round();
    final r = road;
    return r == null ? '$m m away' : '$r · $m m';
  }

  /// Null unless [raw] is a map with finite lat / lng in range.
  static PickupSafePoint? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final lat = _num(raw['lat']);
    final lng = _num(raw['lng']);
    if (lat == null || lng == null) return null;
    if (lat.abs() > 90 || lng.abs() > 180) return null;
    final d = _num(raw['distance_m']);
    return PickupSafePoint(
      lat: lat,
      lng: lng,
      road: PickupSpot.text(raw['road']),
      distanceM: d == null || d < 0 ? 0 : d,
    );
  }

  static double? _num(Object? v) {
    final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.trim());
    return d != null && d.isFinite ? d : null;
  }
}

/// The server's stop check of the ride's pickup (`pickup_hazards`,
/// `pickup_safe_point`). Older servers, and rides checked clean, send
/// nothing: [none].
class PickupStopCheck {
  const PickupStopCheck({this.hazards = const [], this.safePoint});

  static const PickupStopCheck none = PickupStopCheck();

  final List<PickupHazard> hazards;
  final PickupSafePoint? safePoint;

  factory PickupStopCheck.fromRideJson(Map<String, dynamic> json) =>
      PickupStopCheck(
        hazards: PickupHazard.listFrom(json['pickup_hazards']),
        safePoint: PickupSafePoint.tryParse(json['pickup_safe_point']),
      );

  /// Any hazard at all (the server then allows the no-fault
  /// `UNSAFE_PICKUP` cancel).
  bool get hasHazards => hazards.isNotEmpty;

  /// The first hazard worth a warning (not `no_road`), or null.
  PickupHazard? get warning {
    for (final h in hazards) {
      if (h.reason != null) return h;
    }
    return null;
  }

  bool get hasWarning => warning != null;
}
