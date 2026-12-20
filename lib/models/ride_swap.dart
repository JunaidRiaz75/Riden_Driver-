import 'dart:convert';

/// Wrong-car swap (API `RIDE_SWAP_ENABLED`): the machine codes and shapes the
/// driver app reads. Everything is parsed tolerantly: a missing or odd field
/// never throws, it just gives the card less to say. Drivers never see a fare
/// or a PIN, so none of these shapes carries one.

/// Start with a PIN that belongs to another rider's trip nearby: 409
/// `{"detail": {"code": "SWAP_AVAILABLE", "swap": {...}}}`.
const String swapAvailableCode = 'SWAP_AVAILABLE';

/// Accepting a swap offer after its window closed: 409.
const String swapOfferExpiredCode = 'SWAP_OFFER_EXPIRED';

/// Too many wrong PINs on one ride: 429.
const String pinAttemptsCode = 'PIN_ATTEMPTS';

/// 429: this account (or the rider) hit the swap limit.
const String swapLimitCode = 'SWAP_LIMIT';

/// What the driver is told on [swapLimitCode].
const String swapLimitMessage =
    'Swaps are paused on this account — contact support';

/// What the driver is told on [pinAttemptsCode].
const String pinAttemptsMessage =
    'Too many PIN tries. Ask the rider to check their code.';

/// What the driver is told when a swap offer ran out before Accept landed.
const String swapOfferExpiredMessage = 'That offer has expired.';

/// A swap offer never lives longer than this, whatever `expires_at` says (a
/// phone clock far off would otherwise keep a card up for hours).
const Duration swapOfferMaxWindow = Duration(minutes: 2);

/// Window used when a frame carries no readable `expires_at`.
const Duration swapOfferDefaultWindow = Duration(seconds: 60);

String _text(Object? v) => v == null ? '' : v.toString().trim();

int? _metres(Object? v) {
  final n = v is num ? v : num.tryParse(_text(v));
  return n == null || n < 0 ? null : n.round();
}

DateTime? _time(Object? v) {
  final s = _text(v);
  return s.isEmpty ? null : DateTime.tryParse(s)?.toLocal();
}

/// The trip a wrong-PIN Start matched: another rider who booked a car nearby
/// and is sitting in this driver's car.
class SwapCandidate {
  const SwapCandidate({
    required this.rideId,
    required this.riderFirstName,
    required this.dropoffShort,
    required this.rideType,
    this.expiresAt,
  });

  final String rideId;
  final String riderFirstName;
  final String dropoffShort;
  final String rideType;
  final DateTime? expiresAt;

  /// Reads the `swap` object of a 409 `SWAP_AVAILABLE` body; null when the
  /// body does not carry a ride to take.
  static SwapCandidate? fromBody(String body) {
    Object? data;
    try {
      data = json.decode(body);
    } catch (_) {
      return null;
    }
    final detail = data is Map ? data['detail'] : null;
    final swap = detail is Map ? detail['swap'] : null;
    return swap is Map ? tryParse(swap) : null;
  }

  static SwapCandidate? tryParse(Map<dynamic, dynamic> m) {
    final id = _text(m['ride_id'] ?? m['id']);
    if (id.isEmpty) return null;
    return SwapCandidate(
      rideId: id,
      riderFirstName: _text(m['rider_first_name']),
      dropoffShort: _text(m['dropoff_short']),
      rideType: _text(m['ride_type']),
      expiresAt: _time(m['expires_at']),
    );
  }
}

/// A `swap_offer` frame: the driver whose rider left for another car is
/// offered the other car's rider instead.
class SwapOffer {
  const SwapOffer({
    required this.rideId,
    required this.riderFirstName,
    required this.pickupShort,
    required this.dropoffShort,
    required this.rideType,
    required this.expiresAt,
    this.pickupDistanceM,
  });

  final String rideId;
  final String riderFirstName;
  final String pickupShort;
  final String dropoffShort;
  final String rideType;

  /// Metres from the driver to the pickup (`pickup_distance_m`), or null.
  final int? pickupDistanceM;

  /// When the offer runs out, on this phone's clock and capped at
  /// [swapOfferMaxWindow] from [now].
  final DateTime expiresAt;

  Duration remainingAt(DateTime now) {
    final left = expiresAt.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  /// Null for a frame with no ride id.
  static SwapOffer? tryParse(Map<dynamic, dynamic> m, {DateTime? now}) {
    final id = _text(m['ride_id']);
    if (id.isEmpty) return null;
    final at = now ?? DateTime.now();
    final cap = at.add(swapOfferMaxWindow);
    var end = _time(m['expires_at']) ?? at.add(swapOfferDefaultWindow);
    if (end.isAfter(cap)) end = cap;
    return SwapOffer(
      rideId: id,
      riderFirstName: _text(m['rider_first_name']),
      pickupShort: _text(m['pickup_short']),
      dropoffShort: _text(m['dropoff_short']),
      rideType: _text(m['ride_type']),
      expiresAt: end,
      pickupDistanceM: _metres(m['pickup_distance_m']),
    );
  }
}

/// The banner after the driver's own rider got into another Riden car
/// (`ride_swapped_away`).
class SwapAwayNotice {
  const SwapAwayNotice({required this.rideId, required this.riderFirstName});

  final String rideId;
  final String riderFirstName;

  static const String title = 'Your rider got into another Riden car';

  String get body {
    final who = riderFirstName.isEmpty ? 'Your rider\'s' : '$riderFirstName\'s';
    return '$who trip moved to another driver. No effect on your rating.';
  }
}
