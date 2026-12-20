/// The post-drive safety report (ARSB M-05): `GET /rides/{ride_id}/drive-report`.
///
/// ```
/// {ready, retry_after_s?, ride_id, safety_score: 0..100 | null,
///  components: {speed_compliance, smooth_driving, checkin_responsiveness,
///               geofence_compliance},
///  strength, improvement, trend_vs_30d, coaching_suggestions: [str],
///  summary, stats: {distance_km, duration_min, earnings_cad, tip_cad}}
/// ```
///
/// Not ready for the first couple of minutes after a ride (the analysis runs
/// after completion), and never produced for very short rides — callers poll
/// while [ready] is false.
class DriveReport {
  const DriveReport({
    required this.ready,
    required this.rideId,
    this.retryAfterS,
    this.unavailable = false,
    this.safetyScore,
    this.components = const DriveReportComponents(),
    this.strength = '',
    this.improvement = '',
    this.trendDelta,
    this.trendText = '',
    this.coachingSuggestions = const [],
    this.summary = '',
    this.stats = const DriveReportStats(),
  });

  final bool ready;
  final String rideId;

  /// When not ready: how long the server suggests waiting before asking again.
  final int? retryAfterS;

  /// The server will never produce a report for this ride (too short, no data):
  /// stop asking.
  final bool unavailable;

  /// 0–100, or null when the trip had too little data to score.
  final int? safetyScore;
  final DriveReportComponents components;

  /// What went best / what to work on, in the server's words. May be a
  /// component key (`smooth_driving`) — use [humanizeReportKey].
  final String strength;
  final String improvement;

  /// Points above (+) or below (−) the driver's own 30-day average, when the
  /// server sends a number; otherwise [trendText] carries its wording.
  final double? trendDelta;
  final String trendText;
  final List<String> coachingSuggestions;
  final String summary;
  final DriveReportStats stats;

  bool get hasScore => safetyScore != null;

  /// Gentle wording for the score — a low score is "building", never "bad".
  SafetyBand? get band => safetyScore == null ? null : safetyBandFor(safetyScore!);

  factory DriveReport.fromJson(Map<String, dynamic> j) {
    final score = _num(j['safety_score']);
    final safetyScore = score?.round().clamp(0, 100);
    final trendRaw = j['trend_vs_30d'];
    final trendNum = _num(trendRaw);
    return DriveReport(
      ready: j['ready'] is bool ? j['ready'] as bool : safetyScore != null,
      rideId: _str(j['ride_id']),
      retryAfterS: _num(j['retry_after_s'])?.round(),
      unavailable: j['unavailable'] == true,
      safetyScore: safetyScore,
      components: DriveReportComponents.fromJson(_map(j['components'])),
      strength: _str(j['strength']),
      improvement: _str(j['improvement']),
      trendDelta: trendNum?.toDouble(),
      trendText: trendNum == null ? _str(trendRaw) : '',
      coachingSuggestions: [
        for (final s in (j['coaching_suggestions'] is List ? j['coaching_suggestions'] as List : const []))
          if (_str(s).isNotEmpty) _str(s),
      ],
      summary: _str(j['summary']),
      stats: DriveReportStats.fromJson(_map(j['stats'])),
    );
  }
}

class DriveReportComponents {
  const DriveReportComponents({
    this.speedCompliance,
    this.smoothDriving,
    this.checkinResponsiveness,
    this.geofenceCompliance,
  });

  /// Each 0–100, null when the server did not score it.
  final double? speedCompliance;
  final double? smoothDriving;
  final double? checkinResponsiveness;
  final double? geofenceCompliance;

  bool get isEmpty =>
      speedCompliance == null &&
      smoothDriving == null &&
      checkinResponsiveness == null &&
      geofenceCompliance == null;

  factory DriveReportComponents.fromJson(Map<String, dynamic> j) => DriveReportComponents(
        speedCompliance: _percent(j['speed_compliance']),
        smoothDriving: _percent(j['smooth_driving']),
        checkinResponsiveness: _percent(j['checkin_responsiveness']),
        geofenceCompliance: _percent(j['geofence_compliance']),
      );
}

class DriveReportStats {
  const DriveReportStats({
    this.distanceKm,
    this.durationMin,
    this.earningsCad,
    this.tipCad,
  });

  final double? distanceKm;
  final double? durationMin;
  final double? earningsCad;
  final double? tipCad;

  factory DriveReportStats.fromJson(Map<String, dynamic> j) => DriveReportStats(
        distanceKm: _num(j['distance_km'])?.toDouble(),
        durationMin: _num(j['duration_min'])?.toDouble(),
        earningsCad: _num(j['earnings_cad'])?.toDouble(),
        tipCad: _num(j['tip_cad'])?.toDouble(),
      );
}

/// How the score is worded. There is deliberately no "poor": the report is a
/// coaching tool, so the lowest band is still framed as progress.
enum SafetyBand { excellent, great, good, building }

SafetyBand safetyBandFor(int score) {
  if (score >= 90) return SafetyBand.excellent;
  if (score >= 75) return SafetyBand.great;
  if (score >= 60) return SafetyBand.good;
  return SafetyBand.building;
}

String safetyBandLabel(SafetyBand band) => switch (band) {
      SafetyBand.excellent => 'Excellent driving',
      SafetyBand.great => 'Great driving',
      SafetyBand.good => 'Solid driving',
      SafetyBand.building => 'Room to grow',
    };

/// `smooth_driving` -> `Smooth driving`; free text passes through unchanged.
String humanizeReportKey(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '';
  if (!RegExp(r'^[a-z0-9_]+$').hasMatch(s)) return s;
  final spaced = s.replaceAll('_', ' ');
  return spaced[0].toUpperCase() + spaced.substring(1);
}

/// The trend line under the score. Warm either way: a dip is framed as a
/// target, never a warning.
String? driveTrendLine(DriveReport r) {
  final d = r.trendDelta;
  if (d != null) {
    final pts = d.abs().round();
    if (pts == 0) return 'Right on your 30-day average';
    return d > 0
        ? '$pts ${pts == 1 ? 'point' : 'points'} above your 30-day average'
        : '$pts ${pts == 1 ? 'point' : 'points'} to go to match your 30-day average';
  }
  return r.trendText.isEmpty ? null : r.trendText;
}

// ── stat formatting (null shows a dash) ─────────────────────────────────────

String formatReportDistance(double? km) =>
    km == null ? '—' : '${km.toStringAsFixed(km >= 100 ? 0 : 1)} km';

String formatReportDuration(double? minutes) {
  if (minutes == null) return '—';
  final total = minutes.round();
  if (total < 60) return '$total min';
  final h = total ~/ 60;
  final m = total % 60;
  return m == 0 ? '$h h' : '$h h ${m.toString().padLeft(2, '0')} min';
}

/// Money in CAD, e.g. `$12.40`.
String formatReportMoney(double? cad) => cad == null ? '—' : '\$${cad.toStringAsFixed(2)}';

// ── field coercion ──────────────────────────────────────────────────────────

String _str(Object? v) => v == null ? '' : v.toString().trim();

num? _num(Object? v) {
  if (v is num) return v.isFinite ? v : null;
  if (v is String) {
    final n = num.tryParse(v.trim());
    return (n != null && n.isFinite) ? n : null;
  }
  return null;
}

double? _percent(Object? v) => _num(v)?.toDouble().clamp(0.0, 100.0).toDouble();

Map<String, dynamic> _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};
