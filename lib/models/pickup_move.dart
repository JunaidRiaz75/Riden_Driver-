import 'package:riden_driver_app/models/pickup_spot.dart';
import 'package:riden_driver_app/models/pickup_stop_check.dart';
import 'package:riden_driver_app/utils/geo_distance.dart';

/// The driver cancel's `reason_code` for a pickup where the car could not
/// stop safely: a no-fault cancel (not counted in the cancellation rate).
const unsafePickupReasonCode = 'UNSAFE_PICKUP';

/// Its line in the cancel-reason list (and the `reason` text sent with it).
const unsafePickupCancelReason = "Couldn't stop safely";

/// Why the driver asks the rider to meet somewhere else (the `reason` of
/// POST /driver-rides/{id}/pickup-move).
enum PickupMoveReason {
  cantStop('cant_stop', "Can't stop here"),
  noStopping('no_stopping', 'No stopping zone'),
  busStop('bus_stop', 'Bus stop'),
  blocked('blocked', 'Road blocked'),
  other('other', 'Other');

  const PickupMoveReason(this.wire, this.label);
  final String wire;
  final String label;

  /// The reason to pre-select for a pickup with [hazards].
  static PickupMoveReason defaultFor(List<PickupHazard> hazards) =>
      hazards.contains(PickupHazard.busStop) ? busStop : cantStop;
}

/// Pickup-move rules shared by the sheet and the API (the server enforces
/// them too).
class PickupMoveRules {
  PickupMoveRules._();

  /// The new point must be within this of the CURRENT pickup
  /// (PICKUP_MOVE_MAX_M).
  static const double maxDistanceM = 150;
  static const int maxRoadChars = 80;
  static const int maxNoteChars = 200;

  /// How long the rider has to answer when the server sends no expiry.
  static const Duration defaultWindow = Duration(seconds: 90);

  static double distanceM(double lat1, double lng1, double lat2, double lng2) =>
      geoDistanceMeters(lat1, lng1, lat2, lng2);

  static bool withinReach(
    double pickupLat,
    double pickupLng,
    double lat,
    double lng,
  ) => distanceM(pickupLat, pickupLng, lat, lng) <= maxDistanceM;
}

/// What the driver sends: the point, its road (when known), the reason and
/// an optional note.
class PickupMoveDraft {
  const PickupMoveDraft({
    required this.lat,
    required this.lng,
    this.road,
    required this.reason,
    this.note,
  });

  final double lat;
  final double lng;
  final String? road;
  final PickupMoveReason reason;
  final String? note;

  Map<String, Object?> toJson() {
    String? clip(String? s, int max) {
      final t = s?.trim() ?? '';
      if (t.isEmpty) return null;
      return t.length > max ? t.substring(0, max) : t;
    }

    final road = clip(this.road, PickupMoveRules.maxRoadChars);
    final note = clip(this.note, PickupMoveRules.maxNoteChars);
    return {
      'lat': lat,
      'lng': lng,
      'road': ?road,
      'reason': reason.wire,
      'note': ?note,
    };
  }
}

/// One stored request (`ride.pickup_move_requests` item).
class PickupMoveRequest {
  const PickupMoveRequest({
    required this.id,
    required this.lat,
    required this.lng,
    this.road,
    this.reason,
    this.note,
    this.status = 'pending',
    this.createdAt,
    this.expiresAt,
  });

  final String id;
  final double lat;
  final double lng;
  final String? road;
  final String? reason;
  final String? note;

  /// `pending` | `accepted` | `declined` | `expired`.
  final String status;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  bool get isPending => status == 'pending';

  /// How long the rider has to answer: expires_at − created_at when both
  /// are sent and sensible (10 s – 5 min), else 90 s. Measured from the
  /// server's own clock pair, so a phone clock that is off does not matter.
  Duration get window {
    final c = createdAt;
    final e = expiresAt;
    if (c != null && e != null) {
      final w = e.difference(c);
      if (w >= const Duration(seconds: 10) && w <= const Duration(minutes: 5)) {
        return w;
      }
    }
    return PickupMoveRules.defaultWindow;
  }

  static PickupMoveRequest? tryParse(Object? raw) {
    if (raw is! Map) return null;
    double? n(Object? v) {
      final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
      return d != null && d.isFinite ? d : null;
    }

    final id = PickupSpot.text(raw['id']) ?? PickupSpot.text(raw['_id']);
    final lat = n(raw['lat']);
    final lng = n(raw['lng']);
    if (id == null || lat == null || lng == null) return null;
    DateTime? t(Object? v) {
      final s = PickupSpot.text(v);
      return s == null ? null : DateTime.tryParse(s);
    }

    return PickupMoveRequest(
      id: id,
      lat: lat,
      lng: lng,
      road: PickupSpot.text(raw['road']),
      reason: PickupSpot.text(raw['reason']),
      note: PickupSpot.text(raw['note']),
      status: PickupSpot.text(raw['status'])?.toLowerCase() ?? 'pending',
      createdAt: t(raw['created_at']),
      expiresAt: t(raw['expires_at']),
    );
  }
}

/// GET /driver-rides/{id}/pickup-move/suggest:
/// `{hazards, safe_point, pickup: {lat, lng}}`.
class PickupMoveSuggestion {
  const PickupMoveSuggestion({
    this.hazards = const [],
    this.safePoint,
    this.pickupLat,
    this.pickupLng,
  });

  final List<PickupHazard> hazards;
  final PickupSafePoint? safePoint;
  final double? pickupLat;
  final double? pickupLng;

  factory PickupMoveSuggestion.fromJson(Map<dynamic, dynamic> json) {
    final p = json['pickup'];
    double? n(Object? v) {
      final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
      return d != null && d.isFinite ? d : null;
    }

    return PickupMoveSuggestion(
      hazards: PickupHazard.listFrom(json['hazards']),
      safePoint: PickupSafePoint.tryParse(json['safe_point']),
      pickupLat: p is Map ? n(p['lat']) : null,
      pickupLng: p is Map ? n(p['lng']) : null,
    );
  }
}
