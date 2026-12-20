import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';

void main() {
  // A 2.5 km x 1 km box in Vancouver on a 402 x 874 pt screen.
  CameraPosition fit({double top = 150, double bottom = 240}) =>
      MapCacheService.overviewCamera(
        minLat: 49.2790, maxLat: 49.2850,
        minLng: -123.1330, maxLng: -123.1117,
        widthPx: 402, heightPx: 874, topInset: top, bottomInset: bottom,
      );

  test('a city-sized route fits at a city zoom, flat and north-up', () {
    final c = fit();
    expect(c.zoom, inInclusiveRange(13.5, 16.5));
    expect(c.tilt, 0);
    expect(c.bearing, 0);
  });

  test('more room above/below zooms out, never in', () {
    expect(fit(top: 250, bottom: 400).zoom, lessThanOrEqualTo(fit().zoom));
  });

  test('the box ends up inside the visible band', () {
    final c = fit();
    // pixels per degree of longitude / latitude at this zoom (flat map)
    final pxPerDegLng = 256 * math.pow(2, c.zoom) / 360;
    final lngSpanPx = (-123.1117 - -123.1330) * pxPerDegLng;
    expect(lngSpanPx, lessThanOrEqualTo(402 - 2 * 44 + 1));
  });

  test('a single point still gets a street-level zoom', () {
    final c = MapCacheService.overviewCamera(
      minLat: 49.28, maxLat: 49.28, minLng: -123.12, maxLng: -123.12,
      widthPx: 402, heightPx: 874);
    expect(c.zoom, lessThanOrEqualTo(19.0));
    expect(c.zoom, greaterThan(14));
  });

  test('a country-sized box zooms right out but stays valid', () {
    final c = MapCacheService.overviewCamera(
      minLat: 40, maxLat: 60, minLng: -130, maxLng: -60,
      widthPx: 402, heightPx: 874);
    expect(c.zoom, inInclusiveRange(3.0, 6.0));
  });
}

