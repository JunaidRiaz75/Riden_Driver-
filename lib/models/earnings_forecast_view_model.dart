/// Everything the earnings-forecast card and sheet SAY, as plain strings.
///
/// Pure Dart (only `intl`), so formatting is unit tested without a widget:
///  * money comes from the response's own currency code
///    (`NumberFormat.simpleCurrency(name: currency)`); no symbol and no
///    currency is hard-coded;
///  * weekday names and hours are localised for the device's locale, with
///    12/24 h following the device when the caller says which.
library;

import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:riden_driver_app/models/earnings_forecast.dart';

/// What a hidden amount looks like — the same mask EarningController uses.
const String kMaskedAmount = '••••';

/// A Monday, used only to ask intl for weekday names.
final DateTime _aMonday = DateTime(2024, 1, 1);

class ForecastWindowLine {
  final HighDemandWindow window;

  /// "Friday"
  final String day;

  /// "5 PM – 8 PM" or "17:00 – 20:00"
  final String time;

  /// "Thrust ×1.5" / "Your best hours · ×1.6 your usual"
  final String detail;

  const ForecastWindowLine({
    required this.window,
    required this.day,
    required this.time,
    required this.detail,
  });
}

class EarningsForecastViewModel {
  EarningsForecastViewModel(
    this.forecast, {
    String locale = 'en_US',
    this.use24Hour,
  }) : locale = _safeLocale(locale);

  final EarningsForecast forecast;

  /// intl locale name, e.g. "en_CA". Call [prepareLocale] first so its date
  /// data is loaded.
  final String locale;

  /// true = 24 h, false = 12 h, null = whatever [locale] normally uses.
  final bool? use24Hour;

  /// Loads intl's date data for [raw] (the device locale) and returns the
  /// locale name to construct the view-model with: [raw] if intl knows it,
  /// else its language, else en_US. Safe to call repeatedly.
  static Future<String> prepareLocale(String raw) async {
    final canonical = Intl.canonicalizedLocale(raw);
    for (final candidate in <String>{
      canonical,
      Intl.shortLocale(canonical),
      'en_US',
    }) {
      try {
        await initializeDateFormatting(candidate);
        if (DateFormat.localeExists(candidate)) return candidate;
      } catch (_) {
        // try the next candidate
      }
    }
    return 'en_US';
  }

  static String _safeLocale(String raw) {
    final canonical = Intl.canonicalizedLocale(raw);
    for (final candidate in <String>[
      canonical,
      Intl.shortLocale(canonical),
    ]) {
      if (DateFormat.localeExists(candidate)) return candidate;
    }
    return 'en_US';
  }

  // ── money ───────────────────────────────────────────────────────────

  NumberFormat _money(int? decimals) => NumberFormat.simpleCurrency(
    locale: locale,
    name: forecast.currency,
    decimalDigits: decimals,
  );

  String _amount(double v, {int? decimals, required bool hidden}) =>
      hidden ? kMaskedAmount : _money(decimals).format(v);

  bool get hasEstimate => forecast.hasEstimate;

  /// What the driver has earned this week, to the cent.
  String earnedText({bool hidden = false}) =>
      _amount(forecast.earnedSoFar, decimals: null, hidden: hidden);

  /// "$190–$210": whole units, rounded outward so the range never claims to
  /// be tighter than the backend's. One amount when both ends coincide.
  /// Null with no estimate.
  String? rangeText({bool hidden = false}) {
    final band = forecast.estimatedWeek;
    if (band == null) return null;
    if (hidden) return kMaskedAmount;
    final low = band.low.floorToDouble();
    final high = band.high.ceilToDouble();
    final fmt = _money(0);
    return low == high
        ? fmt.format(low)
        : '${fmt.format(low)}–${fmt.format(high)}';
  }

  // ── card ────────────────────────────────────────────────────────────

  static const String noHistoryText = 'Not enough history yet';

  /// The card's one line.
  String cardLabel({bool hidden = false}) => hasEstimate
      ? 'This week: est. ${rangeText(hidden: hidden)}'
      : noHistoryText;

  // ── sheet ───────────────────────────────────────────────────────────

  /// "Week of Sep 28", from the market-local Monday; null if unknown.
  String? get weekLabel {
    final start = forecast.weekStart;
    if (start == null) return null;
    return 'Week of ${DateFormat.MMMd(locale).format(start)}';
  }

  String get confidenceLabel => switch (forecast.confidence) {
    ForecastConfidence.high => 'High confidence',
    ForecastConfidence.medium => 'Medium confidence',
    ForecastConfidence.low => 'Low confidence',
  };

  /// "Based on 40 days of driving over 8 weeks"; a short nudge instead when
  /// there is no estimate.
  String get basedOnText {
    if (!hasEstimate) {
      return 'We need a little more of your driving history to estimate your week.';
    }
    final days = forecast.basedOnDays;
    final weeks = forecast.historyWeeks;
    return 'Based on $days ${days == 1 ? 'day' : 'days'} of driving '
        'over $weeks ${weeks == 1 ? 'week' : 'weeks'}';
  }

  /// Weekday name for the backend's 0 = Monday ... 6 = Sunday.
  String dayName(int dayOfWeek) => DateFormat.EEEE(
    locale,
  ).format(_aMonday.add(Duration(days: dayOfWeek % 7)));

  /// An hour of the day (24 = midnight ending the day) in the device's
  /// 12/24 h style.
  String hourLabel(int hour) {
    final at = DateTime(2024, 1, 1, hour % 24);
    return switch (use24Hour) {
      true => DateFormat.Hm(locale).format(at),
      false => DateFormat('h a', locale).format(at),
      null => DateFormat.j(locale).format(at),
    };
  }

  String _multiplier(double m) => NumberFormat('0.##', locale).format(m);

  List<ForecastWindowLine> get windowLines => [
    for (final w in forecast.windows)
      ForecastWindowLine(
        window: w,
        day: dayName(w.dayOfWeek),
        time: '${hourLabel(w.startHour)} – ${hourLabel(w.endHour)}',
        detail: w.source == ForecastWindowSource.rule
            ? 'Thrust ×${_multiplier(w.multiplier)}'
            : 'Your best hours · ×${_multiplier(w.multiplier)} your usual',
      ),
  ];

  static const String disclaimer =
      'Estimates come only from your own trips and your market’s scheduled '
      'Thrust. They are not a guarantee.';
}
