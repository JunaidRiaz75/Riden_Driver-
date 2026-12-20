import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:riden_driver_app/map/map_types.dart';

import '../theme/app_colors.dart';

/// Shared map markers: a blue person icon for the passenger's separate live
/// position, the supplied blue pin for pickup, numbered violet pins for ride
/// stops, and an orange flag on a pole for the drop-off.
class MapMarkers {
  MapMarkers._();

  static MapIcon? cachedPassenger;
  static MapIcon? cachedDestination;
  static MapIcon? cachedPickup;
  static final Map<int, MapIcon> _stops = {};
  static Future<void>? _loading;

  /// Loads and draws the markers once. Safe to call repeatedly; use
  /// [cachedPassenger] / [cachedDestination] with a default-pin fallback when
  /// synchronous marker creation is needed.
  static Future<void> preload() => _loading ??= () async {
    try {
      cachedPassenger ??= await _drawPassengerPerson();
      cachedDestination ??= await _drawDestination();
      cachedPickup ??= await _drawPickupPin();
    } catch (_) {
      _loading = null; // try again next time; default pins meanwhile
    }
  }();

  static Future<MapIcon> passenger() async {
    await preload();
    return cachedPassenger ??
        MapIcon.defaultMarkerWithHue(MapIcon.hueAzure);
  }

  static Future<MapIcon> destination() async {
    await preload();
    return cachedDestination ??
        MapIcon.defaultMarkerWithHue(MapIcon.hueOrange);
  }

  static Future<MapIcon> pickup() async {
    await preload();
    return cachedPickup ??
        MapIcon.defaultMarkerWithHue(MapIcon.hueAzure);
  }

  /// Pin for ride stop [number] (1 = first stop), violet like the route's end.
  static Future<MapIcon> stop(int number) async {
    final have = _stops[number];
    if (have != null) return have;
    try {
      return _stops[number] = await _drawPin(
        RidenColors.destinationVioletLight,
        RidenColors.destinationVioletDeep,
        label: '$number',
      );
    } catch (_) {
      return MapIcon.defaultMarkerWithHue(MapIcon.hueViolet);
    }
  }

  static Future<MapIcon> _drawPickupPin() async {
    final data = await rootBundle.load('assets/images/pickup_location_pin.png');
    return MapIcon.bytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      width: 32,
      height: 67,
    );
  }

  static Future<MapIcon> _drawPassengerPerson() async {
    const double size = 144;
    const double c = size / 2;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, size, size));

    canvas.drawCircle(
      const Offset(c, c),
      70,
      Paint()..color = const Color(0xFF2D6FE8),
    );

    final tp = TextPainter(textDirection: TextDirection.ltr)
      ..text = TextSpan(
        text: String.fromCharCode(Icons.person_rounded.codePoint),
        style: TextStyle(
          fontSize: 64,
          fontFamily: Icons.person_rounded.fontFamily,
          package: Icons.person_rounded.fontPackage,
          color: Colors.white,
        ),
      )
      ..layout();
    tp.paint(canvas, Offset(c - tp.width / 2, c - tp.height / 2));

    final img = await recorder.endRecording().toImage(
      size.toInt(),
      size.toInt(),
    );
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) {
      return MapIcon.defaultMarkerWithHue(MapIcon.hueAzure);
    }
    return MapIcon.bytes(
      bytes.buffer.asUint8List(),
      width: 44,
      height: 44,
    );
  }

  /// A teardrop pin with a white ring, either with a white centre dot or, given
  /// [label], a number. Tip at the bottom — see [pinAnchor].
  static Future<MapIcon> _drawPin(
    Color light,
    Color deep, {
    String? label,
  }) async {
    const double w = 120, h = 156;
    const double cx = w / 2, cy = 56, r = 46;
    const double tipY = h - 10;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, w, h));

    Path drop(double grow) {
      final circle = Path()
        ..addOval(
          Rect.fromCircle(center: const Offset(cx, cy), radius: r + grow),
        );
      final tri = Path()
        ..moveTo(cx - (r + grow) * 0.84, cy + (r + grow) * 0.55)
        ..lineTo(cx + (r + grow) * 0.84, cy + (r + grow) * 0.55)
        ..lineTo(cx, tipY + grow * 1.4)
        ..close();
      return Path.combine(PathOperation.union, circle, tri);
    }

    canvas.drawPath(
      drop(2).shift(const Offset(0, 4)),
      Paint()
        ..color = const Color(0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawPath(drop(5), Paint()..color = Colors.white);
    canvas.drawPath(
      drop(0),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(cx, cy - r),
          const Offset(cx, tipY),
          [light, deep],
        ),
    );
    if (label == null) {
      canvas.drawCircle(
        const Offset(cx, cy),
        17,
        Paint()..color = Colors.white,
      );
    } else {
      final tp = TextPainter(textDirection: TextDirection.ltr)
        ..text = TextSpan(
          text: label,
          style: const TextStyle(
            fontSize: 56,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        )
        ..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));
    }

    final img = await recorder.endRecording().toImage(w.toInt(), h.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('pin did not render');
    return MapIcon.bytes(
      bytes.buffer.asUint8List(),
      width: 36,
      height: 47,
    );
  }

  static Future<MapIcon> _drawDestination() async {
    const double w = 120, h = 156;
    const double poleX = 38, topY = 14, baseY = 144;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, w, h));

    // A waving pennant hanging from the top of the pole.
    final flag = Path()
      ..moveTo(poleX, topY + 2)
      ..cubicTo(
        poleX + 22,
        topY - 8,
        poleX + 40,
        topY + 12,
        poleX + 70,
        topY + 2,
      )
      ..cubicTo(
        poleX + 62,
        topY + 20,
        poleX + 62,
        topY + 34,
        poleX + 70,
        topY + 52,
      )
      ..cubicTo(poleX + 40, topY + 62, poleX + 22, topY + 42, poleX, topY + 52)
      ..close();
    final pole = RRect.fromRectAndRadius(
      Rect.fromLTRB(poleX - 5, topY - 4, poleX + 5, baseY),
      const Radius.circular(5),
    );
    final poleOutline = RRect.fromRectAndRadius(
      Rect.fromLTRB(poleX - 9, topY - 8, poleX + 9, baseY + 4),
      const Radius.circular(9),
    );

    // Ground shadow where the pole meets the road.
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(poleX, baseY + 2),
        width: 38,
        height: 12,
      ),
      Paint()
        ..color = const Color(0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    // White outline so it reads on any map colour, then the flag and pole.
    final outline = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(poleOutline, Paint()..color = Colors.white);
    canvas.drawPath(flag, outline);
    canvas.drawRRect(pole, Paint()..color = RidenColors.destinationFlagDeep);
    canvas.drawPath(
      flag,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(poleX, topY),
          Offset(poleX + 70, topY + 52),
          [RidenColors.destinationFlagLight, RidenColors.destinationFlagDeep],
        ),
    );
    canvas.drawCircle(
      const Offset(poleX, baseY - 2),
      6,
      Paint()..color = Colors.white,
    );

    final img = await recorder.endRecording().toImage(w.toInt(), h.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) {
      return MapIcon.defaultMarkerWithHue(MapIcon.hueOrange);
    }
    return MapIcon.bytes(
      bytes.buffer.asUint8List(),
      width: 36,
      height: 47,
    );
  }

  /// The pickup and stop pins' tip sits just above the image's bottom edge.
  static const Offset pinAnchor = Offset(0.5, 0.94);

  /// The supplied pickup pin's coordinate is the lower end of its stem.
  static const Offset pickupAnchor = Offset(0.5, 1.0);

  /// The flag pole's foot sits just above the image's bottom edge, left of
  /// centre (the flag flies to the right).
  static const Offset destinationAnchor = Offset(38 / 120, 0.93);
}
