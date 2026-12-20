import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:riden_driver_app/map/map_types.dart';

/// Paints the Thrust-zone map glyph — identical to the ops console's:
/// just the lightning bolts (no badge, no multiplier text), where the
/// bolt count encodes surge intensity and the bolt color escalates with
/// the multiplier.
///
/// Bolt count: 1 ≤1.25× · 2 <1.5× · 3 ≤2× (e.g. 1.75×) · 4 >2×.
/// Tier colors: green → amber → orange → red.
class ThrustZoneIcon {
  ThrustZoneIcon._();

  static final Map<String, MapIcon> _cache = {};

  static const List<Color> tierColors = [
    Color(0xFF0C8F63), // 1 bolt  — mild
    Color(0xFFE0A008), // 2 bolts — surge on
    Color(0xFFF97316), // 3 bolts — high
    Color(0xFFE0263A), // 4 bolts — extreme
  ];

  static int boltCountFor(double multiplier) {
    if (multiplier <= 1.25) return 1;
    if (multiplier < 1.5) return 2;
    if (multiplier <= 2.0) return 3;
    return 4;
  }

  /// One bolt, about 9 × 14, starting [dx] from the left (the demand map
  /// draws the same glyph).
  static Path boltPath(double dx) => Path()
    ..moveTo(dx + 5.4, 2)
    ..lineTo(dx + 1.0, 9.2)
    ..lineTo(dx + 3.9, 9.2)
    ..lineTo(dx + 2.2, 15.6)
    ..lineTo(dx + 7.6, 8.2)
    ..lineTo(dx + 4.6, 8.2)
    ..lineTo(dx + 6.7, 2)
    ..close();

  static Color colorFor(double multiplier) =>
      tierColors[boltCountFor(multiplier) - 1];

  static Future<MapIcon> build(double multiplier,
      {double scale = 3}) async {
    final n = boltCountFor(multiplier);
    final key = '$n-$scale';
    final hit = _cache[key];
    if (hit != null) return hit;

    const step = 10.0;
    final w = n * step + 4;
    const h = 20.0;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(scale);

    final fill = Paint()..color = colorFor(multiplier);
    final outline = Paint()
      ..color = const Color(0xFF141922)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeJoin = StrokeJoin.round;

    for (var i = 0; i < n; i++) {
      final bolt = boltPath(2.0 + i * step);
      canvas.drawPath(bolt, fill);
      canvas.drawPath(bolt, outline);
    }

    final img = await rec
        .endRecording()
        .toImage((w * scale).round(), (h * scale).round());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final icon = MapIcon.bytes(bytes!.buffer.asUint8List(),
        width: w, height: h);
    _cache[key] = icon;
    return icon;
  }
}
