import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:riden_driver_app/map/map_types.dart';

import '../services/route_traffic.dart';
import '../theme/app_colors.dart';

/// The route as the passenger app draws it: a solid dark casing under a solid
/// core that runs light at the start (the car / pickup) to a deeper indigo at
/// the end (the destination). Google Maps has no gradient line, so the core is
/// cut into short opaque runs, each a step darker; overlapping round caps join
/// them without seams. No translucent glow layers.
class RouteGradient {
  RouteGradient._();

  /// One run per ~70 m, between 4 and 20 — few, because live screens re-send
  /// the line while the car moves.
  static const _metersPerRun = 70.0;

  /// Colour of a slow / jammed stretch (the core; the dark casing stays).
  static const Color slowColor = Color(0xFFFFB020);
  static const Color jamColor = Color(0xFFE5383B);

  /// Width at zoom 12 and 18 as a share of the zoom-16 width (the default
  /// casing 7 / 11 / 15 px, core 4 / 7 / 10 px): thicker when zoomed in.
  static ({double z12, double z18}) _zoomed(double w, double lo, double hi) =>
      (z12: (w * lo * 10).round() / 10, z18: (w * hi * 10).round() / 10);
  static ({double z12, double z18}) casingZoomWidths(double w) =>
      _zoomed(w, 7 / 11, 15 / 11);
  static ({double z12, double z18}) coreZoomWidths(double w) =>
      _zoomed(w, 4 / 7, 10 / 7);

  static Set<Polyline> build(
    String id,
    List<LatLng> points, {
    int baseZ = 2,
    double casingWidth = 11,
    double coreWidth = 7,
    /// One level per segment (`points.length - 1`): congestion is drawn in
    /// amber and red over the light-to-dark blue; free-flowing stretches keep
    /// the brand gradient.
    List<TrafficLevel>? traffic,
  }) {
    if (points.length < 2) return const {};
    final out = <Polyline>{
      Polyline(
        polylineId: PolylineId('${id}_casing'),
        points: points,
        color: RidenColors.routeCasing,
        width: casingWidth.round(),
        zoomWidths: casingZoomWidths(casingWidth),
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        zIndex: baseZ,
      ),
    };
    final levels = (traffic != null && traffic.length == points.length - 1)
        ? traffic
        : null;
    final list = runs(points, levels: levels);
    final lens = [for (final r in list) _length(r.points)];
    final total = lens.fold<double>(0, (a, b) => a + b);
    var done = 0.0;
    for (var k = 0; k < list.length; k++) {
      final run = list[k];
      final t = total <= 0 ? 0.5 : ((done + lens[k] / 2) / total).clamp(0.0, 1.0);
      done += lens[k];
      final color = switch (run.level) {
        TrafficLevel.slow => slowColor,
        TrafficLevel.jam => jamColor,
        TrafficLevel.normal =>
          Color.lerp(RidenColors.routeCoreStart, RidenColors.routeCoreEnd, t)!,
      };
      out.add(Polyline(
        polylineId: PolylineId('${id}_core_$k'),
        points: run.points,
        color: color,
        width: coreWidth.round(),
        zoomWidths: coreZoomWidths(coreWidth),
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        // Congestion sits above the free-flow colours where they meet.
        zIndex: baseZ + (run.level == TrafficLevel.normal ? 1 : 2),
      ));
    }
    return out;
  }

  static double _length(List<LatLng> pts) {
    var d = 0.0;
    for (var i = 1; i < pts.length; i++) {
      d += _meters(pts[i - 1], pts[i]);
    }
    return d;
  }

  /// [points] cut into runs of roughly equal length; neighbours share a
  /// vertex. With [levels] (one per segment) a run never spans two traffic
  /// levels, so each can be coloured on its own.
  static List<({List<LatLng> points, TrafficLevel level})> runs(
    List<LatLng> points, {
    List<TrafficLevel>? levels,
  }) {
    TrafficLevel levelAt(int seg) =>
        levels == null ? TrafficLevel.normal : levels[seg];
    if (points.length < 3) {
      return [(points: points, level: levelAt(0))];
    }
    final cum = <double>[0];
    for (var i = 1; i < points.length; i++) {
      cum.add(cum.last + _meters(points[i - 1], points[i]));
    }
    final total = cum.last;
    if (total <= 0) return [(points: points, level: levelAt(0))];
    final n = (total / _metersPerRun).round().clamp(4, 20);
    final out = <({List<LatLng> points, TrafficLevel level})>[];
    var from = 0;
    for (var k = 1; k <= n; k++) {
      var to = from + 1;
      final target = total * k / n;
      while (to < points.length - 1 && cum[to] < target) {
        to++;
      }
      if (k == n) to = points.length - 1;
      // Split [from, to] wherever the traffic level changes.
      var segStart = from;
      for (var i = from + 1; i <= to; i++) {
        final changes = i < to && levelAt(i) != levelAt(i - 1);
        if (changes || i == to) {
          out.add((points: points.sublist(segStart, i + 1), level: levelAt(segStart)));
          segStart = i;
        }
      }
      from = to;
      if (from >= points.length - 1) break;
    }
    return out;
  }

  static double _meters(LatLng a, LatLng b) {
    const r = 6371000.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(b.latitude - a.latitude);
    final dLng = rad(b.longitude - a.longitude);
    final h = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(a.latitude)) * math.cos(rad(b.latitude)) * math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(h)));
  }
}
