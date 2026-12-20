import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/models/demand_zone.dart';
import 'package:riden_driver_app/widgets/thrust_zone_icon.dart';

/// How hot a demand zone is, from its demand level and its Thrust together
/// (2026-12-16 owner: hexagons coloured by surge and demand, with 1 to 3
/// Thrust bolts — 1 quiet, 3 busy).
abstract final class DemandHeat {
  /// Demand: Low 1 · Medium 2 · High / Very high 3.
  static int demandRank(String level) {
    switch (level) {
      case 'VERY_HIGH':
      case 'HIGH':
        return 3;
      case 'MEDIUM':
        return 2;
      default:
        return 1;
    }
  }

  /// Thrust: under 1.2× 1 · 1.2–1.5× 2 · 1.5× and up 3.
  static int thrustRank(double multiplier) =>
      multiplier >= 1.5 ? 3 : (multiplier >= 1.2 ? 2 : 1);

  /// Bolts shown for the zone: the higher of the two ranks.
  static int bolts(DemandZone z) =>
      math.max(demandRank(z.demandLevel), thrustRank(z.surgeMultiplier));

  /// 0–1 for the colour ramp. Very high demand or 2× Thrust and up gets the
  /// top of the ramp, so the hottest spots stand out from ordinary busy ones.
  static double heat(DemandZone z) {
    final top = z.demandLevel == 'VERY_HIGH' || z.surgeMultiplier >= 2;
    return math.min(1.0, bolts(z) / 3 * 0.85 + (top ? 0.15 : 0));
  }

  static const List<(double, Color)> _ramp = [
    (0.0, Color(0xFF6EE7B7)),
    (0.3, Color(0xFF34D399)), // quiet
    (0.57, Color(0xFFFBBF24)), // busy
    (0.74, Color(0xFFF97316)),
    (0.88, Color(0xFFEF4444)), // very busy
    (1.0, Color(0xFFBE185D)), // hottest
  ];

  /// The ramp colour at [v] (0 quiet … 1 hottest).
  static Color colour(double v) {
    final t = v.clamp(0.0, 1.0);
    for (var i = 1; i < _ramp.length; i++) {
      final (b, cb) = _ramp[i];
      if (t <= b) {
        final (a, ca) = _ramp[i - 1];
        return Color.lerp(ca, cb, (t - a) / (b - a))!;
      }
    }
    return _ramp.last.$2;
  }

  /// The legend's swatches, quiet to busy.
  static const List<double> legend = [0.25, 0.45, 0.65, 0.82, 1.0];
}

/// One hexagon tile of the demand layer.
class DemandHex {
  const DemandHex({
    required this.key,
    required this.corners,
    required this.heat,
    required this.zone,
  });

  /// Stable across polls ("q,r" in the fixed grid).
  final String key;
  final List<LatLng> corners;
  final double heat;

  /// The hottest zone covering the tile (a tap offers it).
  final DemandZone zone;

  Color get colour => DemandHeat.colour(heat);
}

/// One bolt badge: one per hotspot. A zone whose centre lies inside a bigger
/// zone shares that zone's badge, which shows the hotter of the two.
class DemandHotspot {
  const DemandHotspot({required this.at, required this.zone, required this.hottest});

  final LatLng at;
  final DemandZone zone;
  final DemandZone hottest;

  int get bolts => DemandHeat.bolts(hottest);
  double get heat => DemandHeat.heat(hottest);
}

/// The hexagon grid over the zones: pointy-top tiles fixed to the ground
/// (so they grow as the driver zooms in), anchored to one origin so
/// neighbouring zones share tiles and a poll redraws the same tiles.
abstract final class DemandHexGrid {
  /// Tile edge, metres (about 590 m across).
  static const double edgeM = 340;

  /// Upper bound on tiles drawn; a market with many large zones gets
  /// bigger tiles instead of thousands of shapes.
  static const int maxTiles = 1500;

  /// Tiles leave a hairline gap between them.
  static const double _inset = 0.93;

  static const double _mPerDegLat = 111320;

  static double _area(List<DemandZone> zones) =>
      zones.fold(0.0, (s, z) => s + math.pi * z.radiusM * z.radiusM);

  /// The tile edge used for [zones]: [edgeM], or larger if the zones would
  /// need more than [maxTiles] tiles.
  static double edgeFor(List<DemandZone> zones) {
    final tileArea = 1.5 * math.sqrt(3) * edgeM * edgeM;
    final tiles = _area(zones) / tileArea;
    if (tiles <= maxTiles) return edgeM;
    return edgeM * math.sqrt(tiles / maxTiles);
  }

  static Iterable<DemandZone> _usable(List<DemandZone> zones) => zones.where(
      (z) => z.radiusM > 0 && !(z.centreLat == 0 && z.centreLng == 0));

  static List<DemandHex> build(List<DemandZone> zones) {
    final usable = _usable(zones).toList();
    if (usable.isEmpty) return const [];
    final edge = edgeFor(usable);
    // Anchor on a 0.1° grid point so the tiles don't move between polls.
    final oLat = (usable.first.centreLat * 10).roundToDouble() / 10;
    final oLng = (usable.first.centreLng * 10).roundToDouble() / 10;
    final mLng = _mPerDegLat * math.cos(oLat * math.pi / 180);
    final dx = math.sqrt(3) * edge, dy = 1.5 * edge;

    final best = <String, (double, DemandZone, double, double)>{};
    for (final z in usable) {
      final zx = (z.centreLng - oLng) * mLng;
      final zy = (z.centreLat - oLat) * _mPerDegLat;
      final reach = z.radiusM * 1.05 + edge;
      final h = DemandHeat.heat(z);
      for (var r = ((zy - reach) / dy).floor(); r <= ((zy + reach) / dy).ceil(); r++) {
        final shift = r.isOdd ? dx / 2 : 0.0;
        for (var q = ((zx - reach - shift) / dx).floor();
            q <= ((zx + reach - shift) / dx).ceil();
            q++) {
          final x = q * dx + shift, y = r * dy;
          final f = math.sqrt((x - zx) * (x - zx) + (y - zy) * (y - zy)) / z.radiusM;
          if (f > 1.05) continue;
          // Strongest at the centre, about half at the edge.
          final v = h * (1 - 0.5 * math.pow(math.min(f, 1.0), 1.4));
          final key = '$q,$r';
          final prev = best[key];
          if (prev == null || v > prev.$1) best[key] = (v, z, x, y);
        }
      }
    }

    return [
      for (final e in best.entries)
        DemandHex(
          key: e.key,
          heat: e.value.$1,
          zone: e.value.$2,
          corners: [
            for (var i = 0; i < 6; i++)
              () {
                final a = (60 * i - 30) * math.pi / 180;
                final cx = e.value.$3 + math.cos(a) * edge * _inset;
                final cy = e.value.$4 + math.sin(a) * edge * _inset;
                return LatLng(oLat + cy / _mPerDegLat, oLng + cx / mLng);
              }(),
          ],
        ),
    ];
  }

  static double _metres(DemandZone a, DemandZone b) {
    final mLng = _mPerDegLat * math.cos(a.centreLat * math.pi / 180);
    final x = (a.centreLng - b.centreLng) * mLng;
    final y = (a.centreLat - b.centreLat) * _mPerDegLat;
    return math.sqrt(x * x + y * y);
  }

  static List<DemandHotspot> hotspots(List<DemandZone> zones) {
    final usable = _usable(zones).toList();
    final out = <DemandHotspot>[];
    for (final z in usable) {
      final inside = usable.any(
          (o) => !identical(o, z) && o.radiusM > z.radiusM && _metres(z, o) < o.radiusM);
      if (inside) continue;
      var hottest = z;
      for (final o in usable) {
        if (identical(o, z) || o.radiusM >= z.radiusM) continue;
        if (_metres(o, z) < z.radiusM && DemandHeat.heat(o) > DemandHeat.heat(hottest)) {
          hottest = o;
        }
      }
      out.add(DemandHotspot(at: LatLng(z.centreLat, z.centreLng), zone: z, hottest: hottest));
    }
    return out;
  }
}

/// The bolt badge drawn on the map at a hotspot: a small pill holding 1–3
/// Thrust bolts in the hotspot's colour (the home map's bolt glyph).
abstract final class DemandBoltIcon {
  static final Map<String, MapIcon> _cache = {};

  static Future<MapIcon> build(int bolts, Color colour, {required bool dark}) async {
    final n = bolts.clamp(1, 3);
    final key = '$n-${colour.toARGB32()}-$dark';
    final hit = _cache[key];
    if (hit != null) return hit;

    const scale = 3.0, pad = 4.0, h = 20.0;
    final w = 11 + n * 8.6;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(scale);
    final pill = RRect.fromRectAndRadius(
        Rect.fromLTWH(pad, pad - 1, w, h), const Radius.circular(10));
    canvas.drawRRect(
      pill.shift(const Offset(0, 1.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? 0.5 : 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawRRect(pill, Paint()..color = dark ? const Color(0xFF1C1A40) : Colors.white);
    if (dark) {
      canvas.drawRRect(
        pill,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = Colors.white.withValues(alpha: 0.14),
      );
    }
    canvas.save();
    canvas.translate(pad + 6.5, pad + 1.6);
    canvas.scale(0.95);
    final fill = Paint()..color = colour;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..strokeJoin = StrokeJoin.round
      ..color = dark
          ? Colors.black.withValues(alpha: 0.35)
          : const Color(0xFF141922).withValues(alpha: 0.55);
    for (var i = 0; i < n; i++) {
      final bolt = ThrustZoneIcon.boltPath(i * 9.0);
      canvas.drawPath(bolt, fill);
      canvas.drawPath(bolt, outline);
    }
    canvas.restore();

    final lw = w + pad * 2, lh = h + pad * 2;
    final img = await rec.endRecording().toImage((lw * scale).round(), (lh * scale).round());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final icon = MapIcon.bytes(bytes!.buffer.asUint8List(), width: lw, height: lh);
    _cache[key] = icon;
    return icon;
  }
}

/// A hexagon tile with white bolts, for the zone list and the legend.
class DemandHexTile extends StatelessWidget {
  const DemandHexTile({super.key, required this.heat, this.bolts = 0, this.size = 46});

  final double heat;
  final int bolts;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _HexTilePainter(heat, bolts),
      );
}

class _HexTilePainter extends CustomPainter {
  _HexTilePainter(this.heat, this.bolts);

  final double heat;
  final int bolts;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 * 0.96;
    final hex = Path();
    for (var i = 0; i < 6; i++) {
      final a = (60 * i - 30) * math.pi / 180;
      final p = c + Offset(math.cos(a), math.sin(a)) * r;
      i == 0 ? hex.moveTo(p.dx, p.dy) : hex.lineTo(p.dx, p.dy);
    }
    hex.close();
    final base = DemandHeat.colour(heat);
    canvas.drawPath(
      hex,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(base, Colors.white, 0.18)!, base],
        ).createShader(Offset.zero & size),
    );
    if (bolts <= 0) return;
    final s = size.shortestSide / 46 * 1.05;
    final width = bolts * 9 * s;
    canvas.save();
    canvas.translate(c.dx - width / 2, c.dy - 8.5 * s);
    canvas.scale(s);
    final fill = Paint()..color = Colors.white;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.black.withValues(alpha: 0.18);
    for (var i = 0; i < bolts; i++) {
      final bolt = ThrustZoneIcon.boltPath(i * 9.0);
      canvas.drawPath(bolt, fill);
      canvas.drawPath(bolt, outline);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HexTilePainter old) => old.heat != heat || old.bolts != bolts;
}
