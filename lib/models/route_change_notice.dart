import 'package:riden_driver_app/utils/money_format.dart';

/// "Est. earnings now C$24.50 (+C$2.10)"
///
/// The main API tells the driver about a mid-ride route change (a stop added
/// or removed, a new destination) as `ride_route_updated` (with
/// `change_type`) and, for a destination change, also as the alias event
/// `destination_changed`. The driver copy of those frames carries the
/// driver's re-quoted net pay, `driver_earning_estimate`, and its change,
/// `driver_earning_estimate_delta` (null when either side is unknown). This
/// parses either frame into the one estimate line the banner adds.
///
/// Amendment 3: the driver never sees the passenger's fare. The rider-side
/// keys (`new_total`, `fare_delta`, `estimated_fare`) are never read here,
/// even when an older server still sends them.
class RouteChangeNotice {
  const RouteChangeNotice({
    required this.rideId,
    required this.estimate,
    this.delta,
    this.currency = '',
    this.newDestination = '',
  });

  final String rideId;

  /// The driver's new net estimate for the trip.
  final double estimate;

  /// Change against the route before (negative when the trip got shorter);
  /// null when the server couldn't say.
  final double? delta;

  /// ISO code from the frame (`CAD`); empty when not sent.
  final String currency;
  final String newDestination;

  /// "Est. earnings now C$24.50 (+C$2.10)"; the bracket only with a
  /// non-zero [delta].
  String get message {
    final d = delta;
    final change = (d == null || d.abs() < 0.005)
        ? ''
        : ' (${d > 0 ? '+' : '−'}${_money(d.abs(), currency)})';
    return 'Est. earnings now ${_money(estimate, currency)}$change';
  }

  /// Identical for the two events describing one change.
  String get dedupeKey =>
      '$rideId|${estimate.toStringAsFixed(2)}|${delta?.toStringAsFixed(2)}|'
      '${newDestination.toLowerCase()}';

  /// Null unless [payload] is a route update for a ride that carries
  /// `driver_earning_estimate` as a real, non-negative number.
  static RouteChangeNotice? tryParse(Map<String, dynamic> payload) {
    final estimate = _n(payload['driver_earning_estimate']);
    if (estimate == null || estimate < 0) return null;
    return RouteChangeNotice(
      rideId: _s(payload['ride_id']),
      estimate: estimate,
      delta: _n(payload['driver_earning_estimate_delta']),
      currency: _s(payload['currency']).toUpperCase(),
      newDestination: _destination(payload['new_destination']),
    );
  }
}

/// Remembers recent route-change notices so the `ride_route_updated` /
/// `destination_changed` pair for one change is handled once.
class RouteChangeDeduper {
  RouteChangeDeduper({
    this.window = const Duration(seconds: 10),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Duration window;
  final DateTime Function() _now;
  final Map<String, DateTime> _seen = {};

  /// True if [key] was already seen within [window]; otherwise records it.
  bool isDuplicate(String key) {
    final now = _now();
    _seen.removeWhere((_, at) => now.difference(at) > window);
    if (_seen.containsKey(key)) return true;
    _seen[key] = now;
    return false;
  }
}

String _money(double v, String currency) => formatMoney(v, currency);

String _s(Object? v) => v?.toString().trim() ?? '';

double? _n(Object? v) {
  double? n;
  if (v is num) {
    n = v.toDouble();
  } else if (v is String) {
    n = double.tryParse(v.trim().replaceAll(RegExp(r'[^0-9.\-]'), ''));
  }
  return (n != null && n.isFinite) ? n : null;
}

/// `new_destination` may be a plain address or an object with one.
String _destination(Object? v) {
  if (v is Map) {
    for (final k in ['address', 'title', 'name']) {
      final s = _s(v[k]);
      if (s.isNotEmpty) return s;
    }
    return '';
  }
  return _s(v);
}
