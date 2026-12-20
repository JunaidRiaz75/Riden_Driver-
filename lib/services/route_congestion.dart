import 'package:riden_driver_app/services/route_traffic.dart';

/// The server a road route came from (`source` of the shared route).
enum RouteSource { mapbox, osrm }

extension RouteSourceWire on RouteSource {
  String get wire => name;
}

/// Mapbox's own traffic on the line it drew (`annotations=congestion`, the
/// `driving-traffic` profile): one level per segment of the geometry, so the
/// colours sit exactly on the drawn road. OSRM has none; the line then falls
/// back to Google's route traffic matched onto it (RouteTraffic.levelsFor).
class RouteCongestion {
  RouteCongestion._();

  static const Set<String> _known = {
    'low',
    'moderate',
    'heavy',
    'severe',
    'unknown',
  };

  /// The congestion of every segment of [route] (one per segment of its
  /// geometry: [pointCount] - 1 values), legs joined in order. Null when the
  /// answer carries none, or a count that does not match the line (it could
  /// not be laid on it). An unrecognised value reads as `unknown`.
  static List<String>? parse(Map route, int pointCount) {
    final legs = route['legs'];
    if (legs is! List || legs.isEmpty || pointCount < 2) return null;
    final out = <String>[];
    for (final leg in legs) {
      final ann = leg is Map ? leg['annotation'] : null;
      final c = ann is Map ? ann['congestion'] : null;
      if (c is! List) return null;
      for (final v in c) {
        out.add(v is String && _known.contains(v) ? v : 'unknown');
      }
    }
    return out.length == pointCount - 1 ? out : null;
  }

  /// One [TrafficLevel] per segment: moderate = amber, heavy / severe = red,
  /// low / unknown = the brand gradient.
  static List<TrafficLevel> levels(List<String> congestion) => [
    for (final c in congestion)
      switch (c) {
        'moderate' => TrafficLevel.slow,
        'heavy' || 'severe' => TrafficLevel.jam,
        _ => TrafficLevel.normal,
      },
  ];
}
