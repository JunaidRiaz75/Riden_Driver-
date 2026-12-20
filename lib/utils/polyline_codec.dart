import 'package:riden_driver_app/map/map_types.dart';

/// The encoded polyline format (Google's algorithm) at any precision:
/// 5 decimals is Google's, 6 is Mapbox / OSRM `polyline6` — the one the
/// shared route is sent in, so the rider draws the driver's line to ~10 cm.
class PolylineCodec {
  PolylineCodec._();

  static String encode(List<LatLng> points, {int precision = 6}) {
    final factor = _factor(precision);
    final out = StringBuffer();
    var lastLat = 0, lastLng = 0;
    for (final p in points) {
      final lat = (p.latitude * factor).round();
      final lng = (p.longitude * factor).round();
      _value(lat - lastLat, out);
      _value(lng - lastLng, out);
      lastLat = lat;
      lastLng = lng;
    }
    return out.toString();
  }

  /// Stops at the first truncated value (what it read so far is returned).
  static List<LatLng> decode(String encoded, {int precision = 6}) {
    final factor = _factor(precision);
    final out = <LatLng>[];
    var index = 0, lat = 0, lng = 0;
    int? next() {
      var shift = 0, result = 0;
      int b;
      do {
        if (index >= encoded.length) return null;
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      return (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
    }

    while (index < encoded.length) {
      final dLat = next();
      final dLng = next();
      if (dLat == null || dLng == null) break;
      lat += dLat;
      lng += dLng;
      out.add(LatLng(lat / factor, lng / factor));
    }
    return out;
  }

  static int _factor(int precision) {
    var f = 1;
    for (var i = 0; i < precision; i++) {
      f *= 10;
    }
    return f;
  }

  static void _value(int v, StringBuffer out) {
    var n = v < 0 ? ~(v << 1) : (v << 1);
    while (n >= 0x20) {
      out.writeCharCode((0x20 | (n & 0x1f)) + 63);
      n >>= 5;
    }
    out.writeCharCode(n + 63);
  }
}
