import 'package:intl/intl.dart';
import 'package:riden_driver_app/models/scheduled_pickup.dart';
import 'package:riden_driver_app/utils/money_format.dart';

/// A pickup or drop-off area on a scheduled ride: a short neighbourhood /
/// city label (no street address before the ride is offered).
class ScheduledArea {
  const ScheduledArea({required this.area, this.lat, this.lng});

  final String area;
  final double? lat;
  final double? lng;

  static ScheduledArea fromJson(Object? raw) {
    if (raw is! Map) return const ScheduledArea(area: '');
    return ScheduledArea(
      area: (raw['area'] ?? '').toString().trim(),
      lat: _double(raw['lat']),
      lng: _double(raw['lng']),
    );
  }
}

/// One scheduled ride a driver can reserve (or has reserved), as
/// GET /driver-rides/scheduled and /scheduled/mine send it. Never carries the
/// rider's name, phone or fare.
class ScheduledRow {
  const ScheduledRow({
    required this.rideId,
    required this.scheduledAt,
    required this.onlineBy,
    required this.pickup,
    required this.dropoff,
    this.distanceKm,
    this.durationMin,
    this.earning,
    this.currency,
    this.rideType = '',
    this.stopCount = 0,
    this.isAirport = false,
    this.reservedByMe = false,
  });

  /// How long before pickup a reserved driver must be online, when the
  /// server sends no `online_by` (SCHEDULED_ONLINE_BY_MINUTES).
  static const Duration onlineLead = Duration(minutes: 30);

  /// Releasing closer than this to pickup is a late release (a strike).
  static const Duration lateReleaseWindow = Duration(hours: 2);

  final String rideId;
  final DateTime scheduledAt; // UTC
  final DateTime onlineBy; // UTC
  final ScheduledArea pickup;
  final ScheduledArea dropoff;
  final double? distanceKm;
  final double? durationMin;
  final double? earning;
  final String? currency;
  final String rideType;
  final int stopCount;
  final bool isAirport;
  final bool reservedByMe;

  /// Null when the row has no ride id or no readable pickup time.
  static ScheduledRow? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['ride_id'] ?? raw['id'] ?? '').toString().trim();
    final at = ScheduledPickup.parse(raw['scheduled_at']);
    if (id.isEmpty || at == null) return null;
    final count = raw['stop_count'];
    return ScheduledRow(
      rideId: id,
      scheduledAt: at,
      onlineBy:
          ScheduledPickup.parse(raw['online_by']) ?? at.subtract(onlineLead),
      pickup: ScheduledArea.fromJson(raw['pickup']),
      dropoff: ScheduledArea.fromJson(raw['dropoff']),
      distanceKm: _double(raw['estimated_distance_km']),
      durationMin: _double(raw['estimated_duration_min']),
      earning: _double(raw['estimated_driver_earning']),
      currency: _string(raw['currency']),
      rideType: (raw['requested_product_name'] ?? '').toString().trim(),
      stopCount: count is num ? count.toInt() : int.tryParse('$count') ?? 0,
      isAirport: raw['is_airport'] == true,
      reservedByMe: raw['reserved_by_me'] == true,
    );
  }

  /// Every readable row in `{items: [...]}` (or a bare list), by pickup time.
  static List<ScheduledRow> listFrom(Object? body) {
    final raw = body is Map ? body['items'] : body;
    if (raw is! List) return const [];
    final rows = raw.map(fromJson).whereType<ScheduledRow>().toList()
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    return rows;
  }

  /// Pickup time: "3:40 PM" today, "Sat 3:40 PM" this week.
  String timeLabel({DateTime? now}) =>
      ScheduledPickup.time(scheduledAt, now: now);

  /// "3:10 PM" (or "Sat 3:10 PM").
  String onlineByLabel({DateTime? now}) =>
      ScheduledPickup.time(onlineBy, now: now);

  /// "Kitsilano → YVR Airport"; "Pickup area" when the server sends none.
  String get routeLabel {
    final from = pickup.area.isEmpty ? 'Pickup area' : pickup.area;
    final to = dropoff.area.isEmpty ? 'Drop-off area' : dropoff.area;
    return '$from → $to';
  }

  /// "12.4 km · 22 min" (either half alone when the other is missing).
  String get tripLabel {
    final parts = <String>[
      if (distanceKm != null) '${distanceKm!.toStringAsFixed(1)} km',
      if (durationMin != null) '${durationMin!.round()} min',
      if (stopCount == 1) '1 stop',
      if (stopCount > 1) '$stopCount stops',
    ];
    return parts.join(' · ');
  }

  /// "C$24.50", or null when the server sends no earning.
  String? get earningLabel =>
      earning == null ? null : formatMoney(earning!, currency);

  /// Releasing at [now] counts as a late release: pickup is 2 hours or less
  /// away.
  bool isLateRelease(DateTime now) =>
      scheduledAt.difference(now.toUtc()) <= lateReleaseWindow;
}

/// GET /driver-rides/scheduled: the rows plus the driver's standing.
class ScheduledBoard {
  const ScheduledBoard({
    this.items = const [],
    this.pausedUntil,
    this.strikes = 0,
    this.maxReservations,
  });

  final List<ScheduledRow> items;

  /// Set while the driver can't reserve (3 late releases in 14 days).
  final DateTime? pausedUntil;
  final int strikes;
  final int? maxReservations;

  /// Strikes that pause reserving (SCHEDULED_STRIKES_LIMIT).
  static const int strikesLimit = 3;

  static ScheduledBoard fromJson(Object? body) {
    if (body is! Map) return ScheduledBoard(items: ScheduledRow.listFrom(body));
    final s = body['strikes'];
    final max = body['max_reservations'];
    return ScheduledBoard(
      items: ScheduledRow.listFrom(body),
      pausedUntil: ScheduledPickup.parse(body['paused_until']),
      strikes: s is num
          ? s.toInt()
          : (s is List ? s.length : int.tryParse('$s') ?? 0),
      maxReservations: max is num ? max.toInt() : int.tryParse('$max'),
    );
  }

  /// Paused right now (a past `paused_until` is not a pause).
  bool isPaused(DateTime now) =>
      pausedUntil != null && pausedUntil!.isAfter(now.toUtc());
}

/// "Tue, Nov 24": the day a pause ends, in the phone's local time.
String scheduledPauseDate(DateTime until) =>
    DateFormat.MMMEd().format(until.toLocal());

/// The paused banner / RESERVATIONS_PAUSED message.
String scheduledPausedMessage(DateTime? until) => until == null
    ? 'Reserving is paused after too many late releases.'
    : 'Reserving is paused until ${scheduledPauseDate(until)} after too many late releases.';

double? _double(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

String? _string(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty || s == 'null' ? null : s;
}
