import 'dart:math' as math;

import 'package:riden_driver_app/map/map_types.dart';

/// How far a road route ends from the point it was asked for.
///
/// Mapbox / OSRM snap the target to the nearest road they know (radiuses
/// unlimited, curb approach). At an airport or in a big car park that road
/// can be an unnamed service road half a kilometre from the real drop-off,
/// and the line used to simply stop there, with "Arrive at the destination"
/// said at the wrong place. When the route ends more than [connectorMinM]
/// short:
/// - a short dashed connector is drawn from the route's end to the pin;
/// - the remaining distance and the arrival guidance aim at the real pin;
/// - no arrival is announced until the car is within the arrival radius of
///   the real pin ([arrivalAllowed]);
/// - past [retryMinM] the route is asked for once more with the last point
///   held to [retryRadiusM] from either side, and that answer is used when
///   it ends closer ([better]).
class RouteEndGap {
  const RouteEndGap({
    required this.routeEnd,
    required this.target,
    required this.meters,
  });

  /// Past this many metres the route counts as ending short.
  static const double connectorMinM = 60;

  /// Past this many metres one bounded re-request is worth it.
  static const double retryMinM = 300;

  /// The re-request's radius for the last point, in metres.
  static const int retryRadiusM = 50;

  /// The last point of the drawn line.
  final LatLng routeEnd;

  /// The point the leg is really for (the drop-off / pickup pin).
  final LatLng target;

  /// Straight-line metres from [routeEnd] to [target].
  final double meters;

  /// The gap between [route]'s last point and [target]; null without a line.
  static RouteEndGap? measure(List<LatLng> route, LatLng target) {
    if (route.isEmpty) return null;
    final end = route.last;
    return RouteEndGap(
      routeEnd: end,
      target: target,
      meters: metresBetween(end, target),
    );
  }

  /// The route ends far enough short to need the connector and pin-aimed
  /// guidance.
  bool get isShort => meters > connectorMinM;

  /// Far enough short for the one bounded re-request.
  bool get worthRetry => meters > retryMinM;

  /// The dashed connector's points (empty when the route is not short).
  List<LatLng> get connector => isShort ? [routeEnd, target] : const [];

  /// The metres still to drive to the real pin: what is left of the line
  /// ([routeLeftM]) plus the connector — never more of the connector than
  /// the car's own straight line to the pin ([straightToTargetM]), so it
  /// keeps counting down past the route's end.
  double remainingM({
    required double routeLeftM,
    required double straightToTargetM,
  }) {
    final left = math.max(0.0, routeLeftM);
    if (!isShort) return left;
    return left + math.min(meters, math.max(0.0, straightToTargetM));
  }

  /// The car is nearer the pin than the line's end is: the road route has
  /// nothing more to offer (a reroute would end at the same spot behind the
  /// car), so leaving the line here is not a missed turn.
  bool inConnectorZone(double straightToTargetM) =>
      isShort && straightToTargetM < meters;

  /// [retry] ends nearer its target than [first].
  static bool better(RouteEndGap? retry, RouteEndGap? first) =>
      retry != null && (first == null || retry.meters < first.meters);

  /// The no-premature-arrival rule: with a route that ends short ([gapM]
  /// past [connectorMinM]), "arrive" is only said once the car is within
  /// [radiusM] of the real pin. A route that reaches the pin is unchanged.
  static bool arrivalAllowed({
    required double? gapM,
    required double straightToTargetM,
    required double radiusM,
  }) =>
      gapM == null || gapM <= connectorMinM || straightToTargetM <= radiusM;

  /// Great-circle metres between [a] and [b].
  static double metresBetween(LatLng a, LatLng b) {
    const r = 6371000.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180;
    final dLng = (b.longitude - a.longitude) * math.pi / 180;
    final la1 = a.latitude * math.pi / 180;
    final la2 = b.latitude * math.pi / 180;
    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(la1) * math.cos(la2) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(h)));
  }
}
