/// Response model for GET /drivers/me/earnings-forecast: this week's earnings
/// so far, an estimated range for the whole week and the recurring high-demand
/// windows. Built by the backend from the driver's own rides only.
///
/// Pure Dart (no Flutter, no GetX) so parsing can be unit tested.
library;

enum ForecastConfidence { low, medium, high }

enum ForecastWindowSource {
  /// The market's configured Thrust / time-pricing schedule.
  rule,

  /// The driver's own best-paying hours.
  history,
}

/// Whole-week total estimate (already earned + still expected).
class ForecastBand {
  final double low;
  final double high;
  const ForecastBand({required this.low, required this.high});
}

/// A recurring weekly window in the MARKET's local time.
/// [dayOfWeek] 0 = Monday ... 6 = Sunday; [startHour] 0-23 inclusive;
/// [endHour] 1-24 exclusive (24 = midnight at the end of that day).
class HighDemandWindow {
  final int dayOfWeek;
  final int startHour;
  final int endHour;
  final double multiplier;
  final ForecastWindowSource source;

  const HighDemandWindow({
    required this.dayOfWeek,
    required this.startHour,
    required this.endHour,
    required this.multiplier,
    required this.source,
  });

  /// Null when the row is not a usable window (the rest of the response is
  /// still shown rather than the whole card failing on one odd row).
  static HighDemandWindow? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final day = _int(raw['day_of_week']);
    final start = _int(raw['start_hour']);
    final end = _int(raw['end_hour']);
    final mult = _num(raw['multiplier']);
    final source = switch (raw['source']) {
      'rule' => ForecastWindowSource.rule,
      'history' => ForecastWindowSource.history,
      _ => null,
    };
    if (day == null || start == null || end == null || mult == null) return null;
    if (source == null) return null;
    if (day < 0 || day > 6) return null;
    if (start < 0 || start > 23 || end < 1 || end > 24 || end <= start) {
      return null;
    }
    return HighDemandWindow(
      dayOfWeek: day,
      startHour: start,
      endHour: end,
      multiplier: mult,
      source: source,
    );
  }
}

class EarningsForecast {
  /// ISO 4217 code of the driver's market, e.g. "CAD". Never assumed.
  final String currency;

  /// Monday of the current week as a calendar date in the market's timezone
  /// (the backend sends midnight with that zone's offset; only the date part
  /// is meaningful, so it is read from the string rather than converted to the
  /// phone's zone).
  final DateTime? weekStart;

  final double earnedSoFar;

  /// Null while the driver has too little history ([reason]).
  final ForecastBand? estimatedWeek;

  final int basedOnDays;
  final int historyWeeks;
  final ForecastConfidence confidence;
  final List<HighDemandWindow> windows;

  /// "insufficient_history" or null.
  final String? reason;

  const EarningsForecast({
    required this.currency,
    required this.weekStart,
    required this.earnedSoFar,
    required this.estimatedWeek,
    required this.basedOnDays,
    required this.historyWeeks,
    required this.confidence,
    required this.windows,
    required this.reason,
  });

  bool get hasEstimate => estimatedWeek != null;

  /// Throws [FormatException] when the body is not a usable forecast (no
  /// currency, no earned amount); callers treat that like any other error.
  factory EarningsForecast.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('earnings forecast is not an object');
    }
    final currency = json['currency']?.toString().trim().toUpperCase() ?? '';
    final earned = _num(json['earned_so_far']);
    if (currency.isEmpty || earned == null) {
      throw const FormatException('earnings forecast is missing fields');
    }

    ForecastBand? band;
    final rawBand = json['estimated_week'];
    if (rawBand is Map) {
      final low = _num(rawBand['low']);
      final high = _num(rawBand['high']);
      if (low != null && high != null) {
        band = ForecastBand(low: low, high: high < low ? low : high);
      }
    }

    final windows = <HighDemandWindow>[];
    final rawWindows = json['high_demand_windows'];
    if (rawWindows is List) {
      for (final w in rawWindows) {
        final parsed = HighDemandWindow.tryParse(w);
        if (parsed != null) windows.add(parsed);
      }
    }

    return EarningsForecast(
      currency: currency,
      weekStart: _calendarDate(json['week_start']),
      earnedSoFar: earned,
      estimatedWeek: band,
      basedOnDays: _int(json['based_on_days']) ?? 0,
      historyWeeks: _int(json['history_weeks']) ?? 0,
      confidence: switch (json['confidence']) {
        'high' => ForecastConfidence.high,
        'medium' => ForecastConfidence.medium,
        _ => ForecastConfidence.low,
      },
      windows: windows,
      reason: json['reason']?.toString(),
    );
  }
}

int? _int(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '');
}

double? _num(Object? v) {
  if (v is num) return v.toDouble();
  return double.tryParse(v?.toString() ?? '');
}

final RegExp _isoDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2})');

DateTime? _calendarDate(Object? raw) {
  final m = _isoDate.firstMatch(raw?.toString() ?? '');
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}
