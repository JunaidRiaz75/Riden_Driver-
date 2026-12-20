/// The "long drive back" advice for one ride, from
/// `GET /ai/skills/deadhead-shield/advice?ride_id=...&wording=template|ai`.
///
/// Advice only: the app shows the server's own text (headline, detail,
/// disclaimer) and never works out a number itself. [numbers] is kept for
/// tests and any later use; nothing on screen is computed from it.
library;

/// How strongly the server warns. Any other value from the server shows
/// nothing.
enum DeadheadVerdict {
  caution,
  strongCaution;

  static DeadheadVerdict? tryParse(Object? v) => switch (v) {
    'caution' => DeadheadVerdict.caution,
    'strong_caution' => DeadheadVerdict.strongCaution,
    _ => null,
  };
}

/// The server's raw figures (`numbers`). Each is null when missing or not a
/// number.
class DeadheadNumbers {
  const DeadheadNumbers({
    this.returnKm,
    this.returnMin,
    this.netHourlyTrip,
    this.netHourlyWithReturn,
    this.backhaulPct,
    this.demandScore,
    this.currency,
  });

  final double? returnKm;
  final int? returnMin;
  final double? netHourlyTrip;
  final double? netHourlyWithReturn;
  final int? backhaulPct;
  final double? demandScore;
  final String? currency;

  static double? _num(Object? v) => v is num ? v.toDouble() : null;
  static int? _int(Object? v) => v is num ? v.round() : null;

  static DeadheadNumbers fromJson(Object? j) {
    if (j is! Map) return const DeadheadNumbers();
    final currency = j['currency'];
    return DeadheadNumbers(
      returnKm: _num(j['return_km']),
      returnMin: _int(j['return_min']),
      netHourlyTrip: _num(j['net_hourly_trip']),
      netHourlyWithReturn: _num(j['net_hourly_with_return']),
      backhaulPct: _int(j['backhaul_pct']),
      demandScore: _num(j['demand_score']),
      currency: currency is String && currency.isNotEmpty ? currency : null,
    );
  }
}

/// One "Plan your way back" suggestion.
class DeadheadStrategyOption {
  const DeadheadStrategyOption({
    required this.kind,
    required this.name,
    this.distanceKm,
    this.note = '',
    this.thrust,
  });

  /// `airport_queue` | `zone` | `area` (anything else is drawn like a zone).
  final String kind;
  final String name;
  final double? distanceKm;
  final String note;

  /// The Thrust multiplier there, or null when none is active.
  final double? thrust;

  bool get isAirportQueue => kind == 'airport_queue';

  /// Null when the entry has no usable name.
  static DeadheadStrategyOption? tryParse(Object? j) {
    if (j is! Map) return null;
    final name = j['name'];
    if (name is! String || name.trim().isEmpty) return null;
    final kind = j['kind'];
    final note = j['note'];
    final km = j['distance_km'];
    final thrust = j['thrust'];
    return DeadheadStrategyOption(
      kind: kind is String ? kind : 'area',
      name: name.trim(),
      distanceKm: km is num && km >= 0 ? km.toDouble() : null,
      note: note is String ? note.trim() : '',
      thrust: thrust is num && thrust > 0 ? thrust.toDouble() : null,
    );
  }
}

class DeadheadAdvice {
  const DeadheadAdvice({
    required this.verdict,
    required this.headline,
    this.detail = '',
    this.disclaimer = '',
    this.numbers = const DeadheadNumbers(),
    this.strategy = const [],
    this.source = 'template',
  });

  final DeadheadVerdict verdict;
  final String headline;
  final String detail;
  final String disclaimer;
  final DeadheadNumbers numbers;
  final List<DeadheadStrategyOption> strategy;

  /// `template` | `ai`.
  final String source;

  /// The advice to show, or null for "show nothing": `shown` not true, an
  /// unknown verdict, no headline, or a body that isn't a JSON object.
  static DeadheadAdvice? tryParse(Object? j) {
    if (j is! Map || j['shown'] != true) return null;
    final verdict = DeadheadVerdict.tryParse(j['verdict']);
    if (verdict == null) return null;
    String text(Object? v) => v is String ? v.trim() : '';
    final headline = text(j['headline']);
    if (headline.isEmpty) return null;
    final raw = j['strategy'];
    final strategy = <DeadheadStrategyOption>[
      if (raw is List)
        for (final o in raw) ?DeadheadStrategyOption.tryParse(o),
    ];
    final source = text(j['source']);
    return DeadheadAdvice(
      verdict: verdict,
      headline: headline,
      detail: text(j['detail']),
      disclaimer: text(j['disclaimer']),
      numbers: DeadheadNumbers.fromJson(j['numbers']),
      strategy: List.unmodifiable(strategy),
      source: source.isEmpty ? 'template' : source,
    );
  }
}
