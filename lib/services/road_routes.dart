import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/route_congestion.dart';
import 'package:riden_driver_app/services/smart_routing.dart';

/// Every road route the app draws or measures itself.
///
/// Mapbox Directions first (it covers every market); our OSRM server only
/// when Mapbox gives nothing. OSRM's map holds a few regions: off it, OSRM
/// still answers "Ok" after moving the points to the nearest road it knows,
/// however far, so an answer that moved a point over [osrmMaxSnapM] is
/// refused. Null means "no road route": draw nothing rather than a wrong line.
///
/// Request URLs carry the driver's position and the Mapbox token, so a URL is
/// never logged — and neither is an exception, whose text can hold one.
class RoadRoutes {
  RoadRoutes._();

  /// Furthest OSRM may move a point and still be believed, in metres (the
  /// same limit the API uses).
  static const double osrmMaxSnapM = 1000;

  static const Duration _timeout = Duration(seconds: 8);

  /// [smart] adds the U-turn-aware options and the alternatives (live
  /// navigation); a preview passes false. [isStale] true = the caller moved
  /// on: no further server is asked. [destinationRadiusM] /
  /// [relaxDestination]: the last point must snap within that many metres,
  /// from either side (the re-request for a route that ended short).
  static Future<RouteOptions?> fetch({
    required LatLng origin,
    List<LatLng> waypoints = const [],
    required LatLng destination,
    double? heading,
    bool smart = true,
    bool Function()? isStale,
    int? destinationRadiusM,
    bool relaxDestination = false,
  }) async {
    bool stale() => isStale?.call() ?? false;

    final mapbox = await _ask(
      (s) => MapboxRouteQuery.build(
        origin: origin,
        waypoints: waypoints,
        destination: destination,
        heading: heading,
        smart: s,
        destinationRadiusM: destinationRadiusM,
        relaxDestination: relaxDestination,
      ),
      smart: smart,
      stale: stale,
      source: RouteSource.mapbox,
    );
    if (mapbox != null || stale()) return mapbox;

    return _ask(
      (s) => OsrmRouteQuery.build(
        origin: origin,
        waypoints: waypoints,
        destination: destination,
        heading: heading,
        smart: s,
        destinationRadiusM: destinationRadiusM,
        relaxDestination: relaxDestination,
      ),
      smart: smart,
      stale: stale,
      maxSnapM: osrmMaxSnapM,
    );
  }

  /// OSRM alone, for a figure the API could not give: it has already tried
  /// Mapbox itself, and this is asked every few seconds.
  static Future<RouteAlternative?> osrmFigures(LatLng from, LatLng to) async =>
      (await _ask(
        (s) => OsrmRouteQuery.build(origin: from, destination: to, smart: s),
        smart: false,
        stale: () => false,
        maxSnapM: osrmMaxSnapM,
      ))?.fastest;

  /// One server: the smart request, and once more plain when the server
  /// understood it but could not honour its options (the plain retry drops
  /// the heading and the alternatives; it keeps the curb approaches).
  static Future<RouteOptions?> _ask(
    Uri? Function(bool smart) build, {
    required bool smart,
    required bool Function() stale,
    double? maxSnapM,
    RouteSource source = RouteSource.osrm,
  }) async {
    final uri = build(smart);
    if (uri == null) return null;
    var res = await _get(uri);
    if (smart &&
        res != null &&
        OsrmRouteQuery.shouldRetryPlain(res.$1, res.$2)) {
      if (stale()) return null;
      final plain = build(false);
      res = plain == null ? null : await _get(plain);
    }
    if (res == null || res.$1 != 200) return null;
    try {
      return RouteOptions.fromOsrm(res.$2, maxSnapM: maxSnapM, source: source);
    } catch (e) {
      debugPrint('📍 [RoadRoutes] unreadable route answer (${e.runtimeType})');
      return null; // the next server, or no line
    }
  }

  static Future<(int, Object?)?> _get(Uri uri) async {
    try {
      final response = await http.get(uri).timeout(_timeout);
      Object? body;
      try {
        body = json.decode(response.body);
      } catch (_) {}
      return (response.statusCode, body);
    } catch (e) {
      debugPrint('📍 [RoadRoutes] route request failed (${e.runtimeType})');
      return null;
    }
  }
}
