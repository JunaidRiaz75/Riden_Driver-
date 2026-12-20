import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'map_types.dart';

/// Turns the app's overlay sets (markers, polylines, circles, polygons,
/// heatmap) into GeoJSON for Mapbox style sources, and holds the style-layer
/// definitions they render with. Pure functions plus icon preparation; the
/// widget ([RidenMap]) decides when to push what.
///
/// Layers go into Mapbox Standard's slots: lines, fills and the heatmap in
/// "middle" (above roads, under labels and 3D buildings), markers in "top"
/// so a pin or the car is never hidden behind a building or a street name —
/// Google drew markers above everything too. Everything has emissive
/// strength 1 so the night light preset doesn't darken our colours.
class MapOverlayStyle {
  MapOverlayStyle._();

  static const heatSource = 'riden-heat';
  static const fillSource = 'riden-fills';
  static const lineSource = 'riden-lines';

  static const heatLayer = 'riden-heat';
  static const fillLayer = 'riden-fills-fill';
  static const fillStrokeLayer = 'riden-fills-stroke';
  static const lineLayer = 'riden-lines-solid';
  static String dashLayer(String key) => 'riden-lines-dash-$key';

  /// Marker groups: how an icon turns and tilts. `vp` faces the screen and
  /// ignores the map's bearing (ordinary pins), `mv` faces the screen but
  /// turns with the map (the car's nav badge), `mm` lies flat on the map.
  static const markerGroups = ['vp', 'mm', 'mv'];
  static String markerSource(String group) => 'riden-markers-$group';
  static String markerLayer(String group) => 'riden-markers-$group';

  static String groupOf(Marker m) {
    if (m.flat) return 'mm';
    return m.rotateWithMap ? 'mv' : 'vp';
  }

  static const String emptyCollection =
      '{"type":"FeatureCollection","features":[]}';

  static String sourceJson() => jsonEncode({'type': 'geojson', 'data': ''});

  static String heatLayerJson(Heatmap? h) {
    final stops = <Object>[0, 'rgba(0,0,0,0)'];
    final colors = h?.gradient.colors ?? const <HeatmapGradientColor>[];
    var last = 0.0;
    for (final c in colors) {
      // Stops must strictly increase.
      final at = math.max(c.startPoint, last + 0.0001);
      last = at;
      stops
        ..add(at)
        ..add(rgba(c.color));
    }
    return jsonEncode({
      'id': heatLayer,
      'type': 'heatmap',
      'source': heatSource,
      'slot': 'middle',
      'paint': {
        'heatmap-weight': ['get', 'w'],
        'heatmap-radius': h?.radiusPx ?? 50,
        'heatmap-opacity': h?.opacity ?? 0.7,
        'heatmap-color': [
          'interpolate',
          ['linear'],
          ['heatmap-density'],
          ...stops,
        ],
      },
    });
  }

  static String fillLayerJson() => jsonEncode({
    'id': fillLayer,
    'type': 'fill',
    'source': fillSource,
    'slot': 'middle',
    'layout': {
      'fill-sort-key': ['get', 'z'],
    },
    'paint': {
      'fill-color': [
        'to-color',
        ['get', 'fill'],
      ],
      'fill-emissive-strength': 1,
    },
  });

  static String fillStrokeLayerJson() => jsonEncode({
    'id': fillStrokeLayer,
    'type': 'line',
    'source': fillSource,
    'slot': 'middle',
    'layout': {
      'line-join': 'round',
      'line-sort-key': ['get', 'z'],
    },
    'paint': {
      'line-color': [
        'to-color',
        ['get', 'stroke'],
      ],
      'line-width': ['get', 'sw'],
      'line-emissive-strength': 1,
    },
  });

  static Map<String, Object> _lineLayer(String id, Object filter) => {
    'id': id,
    'type': 'line',
    'source': lineSource,
    'slot': 'middle',
    'filter': filter,
    'layout': {
      'line-join': 'round',
      'line-cap': 'round',
      'line-sort-key': ['get', 'z'],
    },
    'paint': {
      'line-color': [
        'to-color',
        ['get', 'color'],
      ],
      'line-width': lineWidth,
      'line-emissive-strength': 1,
    },
  };

  /// `w` at zoom 16; a line with `w12` / `w18` (Polyline.zoomWidths) scales
  /// to those at zoom 12 and 18 (and holds them beyond), others stay `w`.
  static const List<Object> lineWidth = [
    'interpolate',
    ['linear'],
    ['zoom'],
    12,
    ['coalesce', ['get', 'w12'], ['get', 'w']],
    16,
    ['get', 'w'],
    18,
    ['coalesce', ['get', 'w18'], ['get', 'w']],
  ];

  static String lineLayerJson() => jsonEncode(
    _lineLayer(lineLayer, [
      '!',
      ['has', 'dash'],
    ]),
  );

  /// One layer per dash pattern ([key] from [dashKey]); Mapbox dash arrays
  /// are in line widths, not data-driven, so each pattern gets its own.
  static String dashLayerJson(String key, List<double> dashes) {
    final layer = _lineLayer(dashLayer(key), [
      '==',
      ['get', 'dash'],
      key,
    ]);
    (layer['paint'] as Map<String, Object>)['line-dasharray'] = dashes;
    return jsonEncode(layer);
  }

  static String markerLayerJson(String group) => jsonEncode({
    'id': markerLayer(group),
    'type': 'symbol',
    'source': markerSource(group),
    'slot': 'top',
    'layout': {
      'icon-image': ['get', 'icon'],
      'icon-anchor': 'center',
      'icon-offset': ['get', 'off'],
      'icon-rotate': ['get', 'rot'],
      'icon-rotation-alignment': group == 'vp' ? 'viewport' : 'map',
      'icon-pitch-alignment': group == 'mm' ? 'map' : 'viewport',
      'icon-allow-overlap': true,
      'icon-ignore-placement': true,
      'symbol-sort-key': ['get', 'z'],
      'symbol-z-order': 'source',
    },
    'paint': {
      'icon-opacity': ['get', 'op'],
      'icon-emissive-strength': 1,
    },
  });

  // ── GeoJSON ────────────────────────────────────────────────────────────

  static String rgba(Color c) =>
      'rgba(${(c.r * 255).round()},${(c.g * 255).round()},'
      '${(c.b * 255).round()},${c.a.toStringAsFixed(3)})';

  static List<double> _coord(LatLng p) => [p.longitude, p.latitude];

  static String _collection(List<Map<String, Object?>> features) =>
      jsonEncode({'type': 'FeatureCollection', 'features': features});

  /// Dash array (in line widths) for [p], or null for a solid line.
  static List<double>? dashArray(Polyline p) {
    if (p.patterns.isEmpty) return null;
    final w = math.max(1, p.width).toDouble();
    return [for (final item in p.patterns) item.length / w];
  }

  static String dashKey(List<double> dashes) =>
      dashes.map((d) => d.toStringAsFixed(2).replaceAll('.', 'p')).join('_');

  static String linesJson(Iterable<Polyline> lines) => _collection([
    for (final l in lines)
      if (l.visible && l.points.length >= 2)
        {
          'type': 'Feature',
          'geometry': {
            'type': 'LineString',
            'coordinates': [for (final p in l.points) _coord(p)],
          },
          'properties': {
            'id': l.polylineId.value,
            'color': rgba(l.color),
            'w': l.width,
            if (l.zoomWidths != null) 'w12': l.zoomWidths!.z12,
            if (l.zoomWidths != null) 'w18': l.zoomWidths!.z18,
            'z': l.zIndex,
            if (dashArray(l) != null) 'dash': dashKey(dashArray(l)!),
          },
        },
  ]);

  static String fillsJson(
    Iterable<Circle> circles,
    Iterable<Polygon> polygons,
  ) => _collection([
    for (final c in circles)
      if (c.visible && c.radius > 0)
        _fillFeature(
          'circle:${c.circleId.value}',
          circleRing(c.center, c.radius),
          c.fillColor,
          c.strokeColor,
          c.strokeWidth,
          c.zIndex,
        ),
    for (final p in polygons)
      if (p.visible && p.points.length >= 3)
        _fillFeature(
          'polygon:${p.polygonId.value}',
          [...p.points, p.points.first],
          p.fillColor,
          p.strokeColor,
          p.strokeWidth,
          p.zIndex,
        ),
  ]);

  static Map<String, Object?> _fillFeature(
    String id,
    List<LatLng> ring,
    Color fill,
    Color stroke,
    int strokeWidth,
    int z,
  ) => {
    'type': 'Feature',
    'geometry': {
      'type': 'Polygon',
      'coordinates': [
        [for (final p in ring) _coord(p)],
      ],
    },
    'properties': {
      'id': id,
      'fill': rgba(fill),
      'stroke': rgba(stroke),
      'sw': strokeWidth,
      'z': z,
    },
  };

  /// A closed 64-point ring [radiusM] metres around [centre] — Mapbox has
  /// no ground-sized circle, so circles are drawn as polygons.
  static List<LatLng> circleRing(LatLng centre, double radiusM) {
    const n = 64;
    const earth = 6371000.0;
    final lat = centre.latitude * math.pi / 180;
    final lng = centre.longitude * math.pi / 180;
    final d = radiusM / earth;
    final ring = <LatLng>[];
    for (var i = 0; i <= n; i++) {
      final b = 2 * math.pi * (i % n) / n;
      final lat2 = math.asin(
        math.sin(lat) * math.cos(d) + math.cos(lat) * math.sin(d) * math.cos(b),
      );
      final lng2 =
          lng +
          math.atan2(
            math.sin(b) * math.sin(d) * math.cos(lat),
            math.cos(d) - math.sin(lat) * math.sin(lat2),
          );
      ring.add(LatLng(lat2 * 180 / math.pi, lng2 * 180 / math.pi));
    }
    return ring;
  }

  static String heatJson(Heatmap? h) {
    if (h == null || h.data.isEmpty) return emptyCollection;
    final maxW = h.data.map((p) => p.weight).fold<double>(0, math.max);
    return _collection([
      for (final p in h.data)
        {
          'type': 'Feature',
          'geometry': {'type': 'Point', 'coordinates': _coord(p.point)},
          'properties': {'w': maxW > 0 ? p.weight / maxW : 0},
        },
    ]);
  }

  /// Markers of one [group]. [sizeOf] gives each icon's logical size, for
  /// turning the marker's fractional anchor into a pixel offset from the
  /// icon's centre.
  static String markersJson(
    Iterable<Marker> markers,
    Size Function(MapIcon) sizeOf,
  ) => _collection([
    for (final m in markers)
      if (m.visible)
        () {
          final s = sizeOf(m.effectiveIcon);
          return <String, Object?>{
            'type': 'Feature',
            'geometry': {'type': 'Point', 'coordinates': _coord(m.position)},
            'properties': {
              'id': m.markerId.value,
              'icon': m.effectiveIcon.id,
              'rot': m.rotation,
              'z': m.zIndexInt,
              'op': m.alpha,
              'off': [
                (0.5 - m.anchor.dx) * s.width,
                (0.5 - m.anchor.dy) * s.height,
              ],
            },
          };
        }(),
  ]);
}

/// A [MapIcon] ready to register with the map: PNG bytes, and the scale that
/// shows them at the icon's logical size.
class PreparedIcon {
  const PreparedIcon(this.png, this.scale, this.logicalSize);
  final Uint8List png;
  final double scale;
  final Size logicalSize;
}

class MapIconPreparer {
  MapIconPreparer._();

  static final Map<String, Future<PreparedIcon>> _cache = {};

  /// Logical sizes of icons already prepared, for synchronous lookups.
  static final Map<String, Size> sizes = {};

  static Future<PreparedIcon> prepare(MapIcon icon, double devicePixelRatio) =>
      _cache[icon.id] ??= _prepare(icon, devicePixelRatio).then((p) {
        sizes[icon.id] = p.logicalSize;
        return p;
      });

  static Future<PreparedIcon> _prepare(MapIcon icon, double dpr) async {
    final hue = icon.hue;
    final png = hue != null ? await _drawPin(hue) : icon.bytes!;
    final px = await _pixelSize(png);
    double? w = icon.width, h = icon.height;
    if (hue != null) {
      w = 27;
      h = 43;
    } else if (w != null && h == null) {
      h = w * px.height / px.width;
    } else if (h != null && w == null) {
      w = h * px.width / px.height;
    } else if (w == null && h == null) {
      final ratio = icon.imagePixelRatio ?? dpr;
      w = px.width / ratio;
      h = px.height / ratio;
    }
    final scale = px.width / w!;
    return PreparedIcon(png, scale, Size(w, h!));
  }

  static Future<Size> _pixelSize(Uint8List bytes) async {
    // PNG: width and height sit big-endian in the IHDR chunk.
    if (bytes.length > 24 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      final b = ByteData.sublistView(bytes);
      return Size(b.getUint32(16).toDouble(), b.getUint32(20).toDouble());
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final desc = await ui.ImageDescriptor.encoded(buffer);
    final size = Size(desc.width.toDouble(), desc.height.toDouble());
    desc.dispose();
    buffer.dispose();
    return size;
  }

  /// A plain teardrop pin in [hue] (Google's default marker stand-in), drawn
  /// at 3x for 27 x 43 logical px.
  static Future<Uint8List> _drawPin(double hue) async {
    const s = 3.0;
    const w = 27 * s, h = 43 * s;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    final colour = HSVColor.fromAHSV(1, hue % 360, 0.85, 0.95).toColor();
    final r = w / 2 - 2 * s;
    const cx = w / 2;
    final cy = r + 2 * s;
    final path = Path()
      ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r))
      ..moveTo(cx - r * 0.82, cy + r * 0.58)
      ..lineTo(cx, h - 1 * s)
      ..lineTo(cx + r * 0.82, cy + r * 0.58)
      ..close();
    canvas.drawPath(path, Paint()..color = colour);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0x55000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 * s,
    );
    canvas.drawCircle(
      Offset(cx, cy),
      r * 0.34,
      Paint()..color = const Color(0x66000000),
    );
    final img = await rec.endRecording().toImage(w.round(), h.round());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }
}
