import 'dart:math' as math;
import 'package:riden_driver_app/map/map_types.dart';

/// Keeps the car marker moving **exactly along a route polyline** instead of
/// cutting straight lines between GPS pings.
///
/// The route is stored as vertices with cumulative distances. A GPS ping is
/// *snapped* to the nearest point on the line and expressed as a
/// distance-along-route ([snap]); the caller eases [progress] toward that
/// target, reading [positionAt] / [bearingAt] each frame so the car glides on
/// the line with a heading tangent to it.
class RouteFollower {
  List<LatLng> _pts = const [];
  List<double> _cum = const [0]; // cumulative metres at each vertex
  double progress = 0; // current distance travelled along the route (metres)

  bool get hasRoute => _pts.length >= 2;
  double get length => _cum.isEmpty ? 0 : _cum.last;

  void setRoute(List<LatLng> pts) {
    if (pts.length < 2) {
      _pts = List.of(pts);
      _cum = const [0];
      progress = 0;
      return;
    }
    _pts = List.of(pts);
    final cum = List<double>.filled(pts.length, 0);
    for (int i = 1; i < pts.length; i++) {
      cum[i] = cum[i - 1] + _dist(pts[i - 1], pts[i]);
    }
    _cum = cum;
    // Reset rather than clamp. `progress` is a distance along one SPECIFIC
    // polyline; carrying it onto a different one puts the car at an unrelated
    // point that merely happens to be the same number of metres in. The caller
    // re-anchors it to the car's real position via snap().
    progress = 0;
  }

  /// Distance-along-route of the point on the line nearest to [p].
  ///
  /// [near] restricts the search to a [window]-metre band around that
  /// distance-along-route. Without it the search is global, so a ping can snap
  /// onto a *different* stretch of route that merely passes close by — which
  /// teleports the car wherever the route doubles back, loops, or runs parallel
  /// to itself. That is common on the approach to a destination.
  ///
  /// Falls back to a global search when the window contains no segments (e.g.
  /// the driver has genuinely jumped, or the route was just replaced).
  double snap(LatLng p, {double? near, double window = 80}) {
    if (!hasRoute) return 0;
    double best = double.infinity;
    double bestDist = 0;
    bool found = false;
    for (int i = 0; i < _pts.length - 1; i++) {
      if (near != null &&
          (_cum[i + 1] < near - window || _cum[i] > near + window)) {
        continue;
      }
      final proj = _projectOnSegment(p, _pts[i], _pts[i + 1]);
      final d = _dist(p, proj.point);
      if (d < best) {
        best = d;
        bestDist = _cum[i] + proj.along;
        found = true;
      }
    }
    if (!found) return near == null ? bestDist : snap(p);
    return bestDist;
  }

  /// Remaining vertices of the route from distance-along-route [d] onward —
  /// for trimming the rendered polyline to the stretch still ahead of the
  /// car, without altering the underlying route. Starts with the exact
  /// interpolated point at [d] (so the trimmed line begins right at the
  /// car, not the nearest original vertex), followed by every original
  /// vertex further along.
  List<LatLng> remainingFrom(double d) {
    if (!hasRoute) return List.of(_pts);
    final start = positionAt(d);
    final rest = <LatLng>[
      for (int i = 0; i < _pts.length; i++)
        if (_cum[i] > d) _pts[i],
    ];
    return [start, ...rest];
  }

  /// Perpendicular distance (metres) from [p] to the nearest point anywhere
  /// on the route — a global search, unlike [snap]'s windowed one, since
  /// this answers a different question ("has the driver left the route at
  /// all?") rather than "where along the route is the car now?". Used to
  /// detect deviation; never used to move the car itself.
  double distanceToRoute(LatLng p) {
    if (!hasRoute) return 0;
    double best = double.infinity;
    for (int i = 0; i < _pts.length - 1; i++) {
      final proj = _projectOnSegment(p, _pts[i], _pts[i + 1]);
      final d = _dist(p, proj.point);
      if (d < best) best = d;
    }
    return best.isFinite ? best : 0;
  }

  LatLng positionAt(double d) {
    if (_pts.isEmpty) return const LatLng(0, 0);
    if (!hasRoute) return _pts.first;
    d = d.clamp(0, _cum.last);
    for (int i = 1; i < _pts.length; i++) {
      if (d <= _cum[i]) {
        final segLen = _cum[i] - _cum[i - 1];
        final t = segLen == 0 ? 0.0 : (d - _cum[i - 1]) / segLen;
        return LatLng(
          _pts[i - 1].latitude + (_pts[i].latitude - _pts[i - 1].latitude) * t,
          _pts[i - 1].longitude +
              (_pts[i].longitude - _pts[i - 1].longitude) * t,
        );
      }
    }
    return _pts.last;
  }

  double bearingAt(double d) {
    if (!hasRoute) return 0;
    d = d.clamp(0, _cum.last);
    for (int i = 1; i < _pts.length; i++) {
      if (d <= _cum[i] + 0.001) return _bearing(_pts[i - 1], _pts[i]);
    }
    return _bearing(_pts[_pts.length - 2], _pts.last);
  }

  /// Travel direction at [d], taken across a short [span] of route either
  /// side of it rather than from the one segment [d] sits on. The car then
  /// starts turning as it enters a bend instead of snapping by the full
  /// angle at the vertex, and sub-metre zig-zags in the route geometry can't
  /// flick it sideways.
  double headingAt(double d, {double span = 6}) {
    if (!hasRoute) return 0;
    final a = positionAt(d - span);
    final b = positionAt(d + span);
    if (_dist(a, b) < 0.5) return bearingAt(d);
    return _bearing(a, b);
  }

  // ── geometry helpers ──────────────────────────────────────────────────────

  static double _dist(LatLng a, LatLng b) {
    const r = 6371000.0; // metres
    final dLat = _rad(b.latitude - a.latitude);
    final dLng = _rad(b.longitude - a.longitude);
    final la1 = _rad(a.latitude), la2 = _rad(b.latitude);
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(la1) * math.cos(la2) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(h)));
  }

  static double _bearing(LatLng a, LatLng b) {
    final la1 = _rad(a.latitude), la2 = _rad(b.latitude);
    final dLng = _rad(b.longitude - a.longitude);
    final y = math.sin(dLng) * math.cos(la2);
    final x = math.cos(la1) * math.sin(la2) -
        math.sin(la1) * math.cos(la2) * math.cos(dLng);
    return (_deg(math.atan2(y, x)) + 360) % 360;
  }

  static _Proj _projectOnSegment(LatLng p, LatLng a, LatLng b) {
    final latRef = _rad(a.latitude);
    double mx(double lng) => lng * math.cos(latRef);
    final ax = mx(a.longitude), ay = a.latitude;
    final bx = mx(b.longitude), by = b.latitude;
    final px = mx(p.longitude), py = p.latitude;
    final dx = bx - ax, dy = by - ay;
    final seg2 = dx * dx + dy * dy;
    double t = seg2 == 0 ? 0 : ((px - ax) * dx + (py - ay) * dy) / seg2;
    t = t.clamp(0.0, 1.0);
    final proj = LatLng(
      a.latitude + (b.latitude - a.latitude) * t,
      a.longitude + (b.longitude - a.longitude) * t,
    );
    return _Proj(proj, _dist(a, proj));
  }

  static double _rad(double d) => d * math.pi / 180.0;
  static double _deg(double r) => r * 180.0 / math.pi;
}

class _Proj {
  final LatLng point;
  final double along; // metres from segment start to the projection
  const _Proj(this.point, this.along);
}
