import 'dart:math' as math;

import 'package:riden_driver_app/map/map_types.dart';

/// How busy the road is, as Google reports it along a route.
enum TrafficLevel { normal, slow, jam }

/// Traffic along a route, from the backend (`GET /driver-rides/route-traffic`):
/// Google's polyline for the route plus intervals of point indexes with a
/// level. [levelsFor] maps that onto OUR route line (the OSRM one the car
/// follows), which is nearly the same road but not the same points.
class RouteTraffic {
  RouteTraffic({
    required this.points,
    required List<TrafficLevel> pointLevels,
    this.delayMin,
  }) : _pointLevels = pointLevels;

  /// Google's route, decoded.
  final List<LatLng> points;
  final List<TrafficLevel> _pointLevels; // one per point (the segment after it)
  final int? delayMin;

  bool get isEmpty => points.length < 2;

  /// True when any stretch is slower than normal.
  bool get hasCongestion => _pointLevels.any((l) => l != TrafficLevel.normal);

  static RouteTraffic? fromJson(Map<String, dynamic> j) {
    if (j['traffic_aware'] != true) return null;
    final enc = j['polyline'];
    if (enc is! String || enc.isEmpty) return null;
    final pts = decodePolyline(enc);
    if (pts.length < 2) return null;
    final levels = List<TrafficLevel>.filled(pts.length, TrafficLevel.normal);
    final intervals = j['intervals'];
    if (intervals is List) {
      for (final i in intervals) {
        if (i is! Map) continue;
        final start = (i['start_polyline_point_index'] as num?)?.toInt() ?? 0;
        final endRaw = (i['end_polyline_point_index'] as num?)?.toInt();
        if (start < 0 || start >= pts.length) continue; // malformed interval
        final end = (endRaw ?? pts.length - 1).clamp(start, pts.length - 1);
        final level = switch (i['traffic']) {
          'SLOW' => TrafficLevel.slow,
          'TRAFFIC_JAM' => TrafficLevel.jam,
          _ => TrafficLevel.normal,
        };
        for (var k = start; k < end && k < levels.length; k++) {
          levels[k] = level; // the segment k -> k+1
        }
      }
    }
    return RouteTraffic(
      points: pts,
      pointLevels: levels,
      delayMin: (j['delay_min'] as num?)?.toInt(),
    );
  }

  /// The traffic level of each segment of [route] (so `route.length - 1`
  /// values). A segment gets the level of the nearest stretch of Google's
  /// route; further than [maxSnapM] from it (the routes took different roads,
  /// or this part of our route is beyond the traffic request) it is normal.
  List<TrafficLevel> levelsFor(List<LatLng> route, {double maxSnapM = 60}) {
    if (route.length < 2) return const [];
    if (isEmpty) {
      return List.filled(route.length - 1, TrafficLevel.normal);
    }
    final out = List<TrafficLevel>.filled(route.length - 1, TrafficLevel.normal);
    // One cosine for the whole route: it is a few km, so latitude barely moves.
    final cosLat = math.cos(route.first.latitude * math.pi / 180);
    for (var i = 0; i < route.length - 1; i++) {
      final mid = LatLng(
        (route[i].latitude + route[i + 1].latitude) / 2,
        (route[i].longitude + route[i + 1].longitude) / 2,
      );
      var best = double.infinity;
      var bestSeg = -1;
      for (var k = 0; k < points.length - 1; k++) {
        final d = _distToSegmentM(mid, points[k], points[k + 1], cosLat);
        if (d < best) {
          best = d;
          bestSeg = k;
        }
      }
      if (bestSeg >= 0 && best <= maxSnapM) out[i] = _pointLevels[bestSeg];
    }
    return out;
  }

  /// Google's encoded polyline algorithm.
  static List<LatLng> decodePolyline(String encoded) {
    final out = <LatLng>[];
    var index = 0, lat = 0, lng = 0;
    while (index < encoded.length) {
      var shift = 0, result = 0;
      int b;
      do {
        if (index >= encoded.length) return out;
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      shift = 0;
      result = 0;
      do {
        if (index >= encoded.length) return out;
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      out.add(LatLng(lat / 1e5, lng / 1e5));
    }
    return out;
  }

  // Flat-earth distance from [p] to the segment [a]-[b], in metres (fine at
  // route scale).
  static double _distToSegmentM(LatLng p, LatLng a, LatLng b, double cosLat) {
    const mPerDeg = 111320.0;
    double x(LatLng q) => (q.longitude - p.longitude) * mPerDeg * cosLat;
    double y(LatLng q) => (q.latitude - p.latitude) * mPerDeg;
    final ax = x(a), ay = y(a), bx = x(b), by = y(b);
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    var t = len2 == 0 ? 0.0 : (-(ax * dx + ay * dy) / len2);
    t = t.clamp(0.0, 1.0);
    final px = ax + t * dx, py = ay + t * dy;
    return math.sqrt(px * px + py * py);
  }
}
