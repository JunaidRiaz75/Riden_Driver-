/// The driver's own SOS incident, as `DriverSOSView` in DESIGN.md §3.1.
///
/// It never carries dispatcher names or ids: `acknowledged` true is all the
/// app needs to say "A Riden safety agent is on it".
class DriverSosView {
  const DriverSosView({
    required this.id,
    this.rideId,
    this.status = 'open',
    this.acknowledged = false,
    this.assigned = false,
    this.canCancel = false,
    this.cancelUntil,
    this.reporterMarkedSafeAt,
    this.resolution,
    this.locationIntervalS = defaultLocationIntervalS,
    this.message = '',
  });

  static const int defaultLocationIntervalS = 5;

  final String id;
  final String? rideId;

  /// open | acknowledged | resolved.
  final String status;
  final bool acknowledged;
  final bool assigned;

  /// The server's word on whether "Cancel — false alarm" still works.
  final bool canCancel;

  /// When the false-alarm window closes (server clock).
  final DateTime? cancelUntil;
  final DateTime? reporterMarkedSafeAt;

  /// `false_alarm` when the driver cancelled it; otherwise the dispatcher's.
  final String? resolution;

  /// Seconds between location posts while the SOS screen is open.
  final int locationIntervalS;

  /// Short driver copy from the server ("Riden safety team alerted. …").
  final String message;

  bool get isResolved => status == 'resolved';
  bool get isActive => !isResolved;
  bool get markedSafe => reporterMarkedSafeAt != null;

  static DriverSosView? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] ?? raw['incident_id'])?.toString() ?? '';
    if (id.isEmpty) return null;
    final status = (raw['status']?.toString() ?? 'open').toLowerCase();
    final interval = raw['location_interval_s'];
    final parsedInterval = interval is num
        ? interval.toInt()
        : int.tryParse(interval?.toString() ?? '');
    return DriverSosView(
      id: id,
      rideId: _str(raw['ride_id']),
      status: status,
      acknowledged: raw['acknowledged'] == true || status == 'acknowledged',
      assigned: raw['assigned'] == true,
      canCancel: raw['can_cancel'] == true,
      cancelUntil: _time(raw['cancel_until']),
      reporterMarkedSafeAt: _time(raw['reporter_marked_safe_at']),
      resolution: _str(raw['resolution']),
      locationIntervalS:
          (parsedInterval == null || parsedInterval <= 0) ? defaultLocationIntervalS : parsedInterval,
      message: raw['message']?.toString() ?? '',
    );
  }

  /// The `DriverSOSResponse` of POST /driver/sos: the view under `incident`,
  /// with the top-level `cancel_until` filling in when the view lacks it.
  static DriverSosView? fromCreateResponse(Object? raw) {
    if (raw is! Map) return null;
    final nested = fromJson(raw['incident']);
    final view = nested ?? fromJson(raw);
    if (view == null) return null;
    if (view.cancelUntil != null) return view;
    final until = _time(raw['cancel_until']);
    return until == null ? view : view.copyWith(cancelUntil: until);
  }

  DriverSosView copyWith({
    String? status,
    bool? acknowledged,
    bool? assigned,
    bool? canCancel,
    DateTime? cancelUntil,
    DateTime? reporterMarkedSafeAt,
    String? resolution,
    String? message,
  }) =>
      DriverSosView(
        id: id,
        rideId: rideId,
        status: status ?? this.status,
        acknowledged: acknowledged ?? this.acknowledged,
        assigned: assigned ?? this.assigned,
        canCancel: canCancel ?? this.canCancel,
        cancelUntil: cancelUntil ?? this.cancelUntil,
        reporterMarkedSafeAt: reporterMarkedSafeAt ?? this.reporterMarkedSafeAt,
        resolution: resolution ?? this.resolution,
        locationIntervalS: locationIntervalS,
        message: message ?? this.message,
      );

  static String? _str(Object? v) {
    final s = v?.toString() ?? '';
    return s.isEmpty ? null : s;
  }

  static DateTime? _time(Object? v) {
    final s = v?.toString() ?? '';
    if (s.isEmpty) return null;
    final t = DateTime.tryParse(s);
    if (t == null) return null;
    // The API writes naive UTC timestamps; read them as UTC, not local.
    if (!t.isUtc && !RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(s)) {
      return DateTime.utc(t.year, t.month, t.day, t.hour, t.minute, t.second,
          t.millisecond, t.microsecond);
    }
    return t.toUtc();
  }
}

/// Where the SOS was raised (`source` on POST /driver/sos).
enum SosSource {
  appButton('app_button'),
  appSupport('app_support'),
  carplay('carplay'),
  androidAuto('android_auto');

  const SosSource(this.wire);
  final String wire;

  bool get isCar => this == carplay || this == androidAuto;
}

/// One position for the SOS: where the driver is, how sure and how fast.
class SosFix {
  const SosFix({
    required this.latitude,
    required this.longitude,
    this.accuracyM,
    this.speedKmh,
    this.heading,
    this.at,
  });

  final double latitude;
  final double longitude;
  final double? accuracyM;
  final double? speedKmh;
  final double? heading;
  final DateTime? at;

  // The API's bounds (app/schemas/sos.py, DriverSOSPressRequest and
  // DriverSOSLocationRequest): a value outside them is a 422 for the whole
  // body, so an SOS must never carry one.
  static const double maxAccuracyM = 100000;
  static const double maxSpeedKmh = 400;

  /// Latitude and longitude are real numbers inside the WGS84 range.
  bool get hasValidPosition =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;

  /// Fields shared by POST /driver/sos and POST /driver/sos/{id}/location.
  ///
  /// Out-of-range telemetry (a GPS speed spike, a bogus accuracy) is left
  /// out rather than sent; a heading is folded into [0, 360). [minimal]
  /// sends the position alone. An invalid position sends nothing: the
  /// server then uses the last position it knows.
  Map<String, dynamic> toJson({bool minimal = false}) {
    if (!hasValidPosition) return {};
    final acc = accuracyM;
    final speed = speedKmh;
    final head = heading;
    return {
      'latitude': latitude,
      'longitude': longitude,
      if (!minimal && acc != null && acc.isFinite && acc >= 0 && acc <= maxAccuracyM)
        'accuracy_m': acc,
      if (!minimal && speed != null && speed.isFinite && speed >= 0 && speed <= maxSpeedKmh)
        'speed_kmh': speed,
      if (!minimal && head != null && head.isFinite && head >= 0) 'heading': head % 360,
    };
  }
}
