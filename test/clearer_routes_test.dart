// Part 3 "clearer, more accurate routes" (driver app): curb approaches on
// every Directions request, Mapbox's own congestion on the drawn line (Google's
// route traffic only as the OSRM fallback), and a route line that thickens
// with zoom.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/place_nav_controller.dart';
import 'package:riden_driver_app/map/map_overlay_style.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:riden_driver_app/services/road_routes.dart';
import 'package:riden_driver_app/services/route_congestion.dart';
import 'package:riden_driver_app/services/route_traffic.dart';
import 'package:riden_driver_app/services/smart_routing.dart';
import 'package:riden_driver_app/utils/polyline_codec.dart';
import 'package:riden_driver_app/utils/route_gradient.dart';

import 'support/device_harness.dart';

const _from = LatLng(49.28, -123.12);
const _to = LatLng(49.2821, -123.1181);
const _stop = LatLng(49.281, -123.119);

/// A Directions answer: three points, and [congestion] per leg when given.
Map<String, Object> _answer({
  List<List<String>>? congestion,
  String code = 'Ok',
}) => {
  'code': code,
  'routes': [
    if (code == 'Ok')
      {
        'duration': 300,
        'distance': 2700,
        'geometry': {
          'coordinates': [
            [-123.1200, 49.2800],
            [-123.1190, 49.2810],
            [-123.1180, 49.2820],
          ],
        },
        'legs': [
          for (final c in congestion ?? const [<String>[]])
            {
              'steps': const [],
              if (congestion != null) 'annotation': {'congestion': c},
            },
        ],
      },
  ],
};

bool _isMapbox(http.Request r) => r.url.host == 'api.mapbox.com';

Map<String, dynamic> _json(String s) => jsonDecode(s) as Map<String, dynamic>;

void main() {
  group('curb approaches on every request', () {
    late Wire wire;
    setUp(() {
      wire = Wire();
      MapboxConfig.enableForTests();
    });
    tearDown(MapboxConfig.disableForTests);

    Future<T> serve<T>(
      Responder mapbox,
      Responder osrm,
      Future<T> Function() body,
    ) => withServer(
      wire,
      (r) async => _isMapbox(r) ? await mapbox(r) : await osrm(r),
      body,
    );
    http.Response down(http.Request _) => json({'message': 'down'}, 503);

    test('preview / history / early drop-off (plain RoadRoutes.fetch): '
        'curb at the destination on Mapbox and on OSRM', () async {
      await serve(
        down,
        (_) => json(_answer()),
        () => RoadRoutes.fetch(origin: _from, destination: _to, smart: false),
      );
      expect(wire.requests, hasLength(2));
      for (final r in wire.requests) {
        expect(r.url.queryParameters['approaches'], 'unrestricted;curb');
        expect(r.url.query, isNot(contains('bearings')));
        expect(r.url.queryParameters['geometries'], 'geojson');
      }
    });

    test('place navigation asks for the curb too', () async {
      await serve(
        (_) => json(_answer()),
        down,
        () => PlaceNavController.fetchRoadRoute(_from, _to),
      );
      expect(
        wire.requests.single.url.queryParameters['approaches'],
        'unrestricted;curb',
      );
    });

    test('every stop is a curb approach', () {
      final q = MapboxRouteQuery.build(
        origin: _from,
        waypoints: const [_stop],
        destination: _to,
        smart: false,
      )!.queryParameters;
      expect(q['approaches'], 'unrestricted;curb;curb');
      expect(
        OsrmRouteQuery.build(
          origin: _from,
          waypoints: const [_stop],
          destination: _to,
          smart: false,
        ).queryParameters['approaches'],
        'unrestricted;curb;curb',
      );
    });

    test(
      'the plain retry keeps the curb, drops heading and alternatives',
      () async {
        await serve(
          (r) => r.url.query.contains('bearings')
              ? json(_answer(code: 'NoSegment'))
              : json(_answer()),
          down,
          () => RoadRoutes.fetch(origin: _from, destination: _to, heading: 90),
        );
        expect(wire.requests, hasLength(2));
        final smart = wire.requests.first.url.queryParameters;
        final retry = wire.requests.last.url.queryParameters;
        expect(smart['bearings'], isNotNull);
        expect(smart['alternatives'], 'true');
        expect(retry['approaches'], 'unrestricted;curb');
        expect(retry.containsKey('bearings'), isFalse);
        expect(retry.containsKey('radiuses'), isFalse);
        expect(retry.containsKey('alternatives'), isFalse);
        expect(retry['annotations'], 'congestion');
      },
    );
  });

  group('congestion annotations', () {
    setUp(MapboxConfig.enableForTests);
    tearDown(MapboxConfig.disableForTests);

    test('asked on driving-traffic only (live and plain)', () {
      for (final smart in [true, false]) {
        expect(
          MapboxRouteQuery.build(
            origin: _from,
            waypoints: const [_stop],
            destination: _to,
            smart: smart,
          )!.queryParameters['annotations'],
          'congestion',
        );
        final long = MapboxRouteQuery.build(
          origin: _from,
          waypoints: const [_stop, _stop],
          destination: _to,
          smart: smart,
        )!;
        expect(long.path, contains('/mapbox/driving/'));
        expect(long.queryParameters.containsKey('annotations'), isFalse);
      }
      expect(
        OsrmRouteQuery.build(origin: _from, destination: _to).query,
        isNot(contains('annotations')),
      );
    });

    test('parsed per segment, legs joined, odd values read as unknown', () {
      final route = {
        'legs': [
          {
            'annotation': {
              'congestion': ['low'],
            },
          },
          {
            'annotation': {
              'congestion': ['severe', 'gridlock'],
            },
          },
        ],
      };
      expect(RouteCongestion.parse(route, 4), ['low', 'severe', 'unknown']);
      // A count that does not fit the line cannot be laid on it.
      expect(RouteCongestion.parse(route, 3), isNull);
      // One leg without an annotation: none at all.
      expect(
        RouteCongestion.parse({
          'legs': [
            {
              'annotation': {
                'congestion': ['low'],
              },
            },
            {'steps': []},
          ],
        }, 3),
        isNull,
      );
      expect(RouteCongestion.parse({'legs': []}, 3), isNull);
    });

    test('levels: moderate amber, heavy / severe red, the rest brand', () {
      expect(
        RouteCongestion.levels([
          'low',
          'moderate',
          'heavy',
          'severe',
          'unknown',
        ]),
        [
          TrafficLevel.normal,
          TrafficLevel.slow,
          TrafficLevel.jam,
          TrafficLevel.jam,
          TrafficLevel.normal,
        ],
      );
    });

    test('a Mapbox route carries its source and congestion; OSRM none', () {
      final mb = RouteOptions.fromOsrm(
        _answer(
          congestion: [
            ['moderate', 'heavy'],
          ],
        ),
        source: RouteSource.mapbox,
      )!.fastest;
      expect(mb.source, RouteSource.mapbox);
      expect(mb.congestion, ['moderate', 'heavy']);
      final osrm = RouteOptions.fromOsrm(_answer())!.fastest;
      expect(osrm.source, RouteSource.osrm);
      expect(osrm.congestion, isNull);
    });

    test('the line is coloured from it', () {
      final pts = [
        for (var i = 0; i < 9; i++) LatLng(49.2, -123.1 + i * 0.0014),
      ];
      final congestion = [
        'low',
        'low',
        'moderate',
        'moderate',
        'heavy',
        'low',
        'low',
        'severe',
      ];
      final lines = RouteGradient.build(
        'r',
        pts,
        traffic: RouteCongestion.levels(congestion),
      );
      final colours = lines.map((l) => l.color).toSet();
      expect(colours, contains(RouteGradient.slowColor));
      expect(colours, contains(RouteGradient.jamColor));
    });
  });

  group('route width scales with zoom', () {
    test('the line layer interpolates on zoom', () {
      final paint = _json(MapOverlayStyle.lineLayerJson())['paint'] as Map;
      final w = paint['line-width'] as List;
      expect(w.take(3).toList(), [
        'interpolate',
        ['linear'],
        ['zoom'],
      ]);
      expect(w[3], 12);
      expect(w[5], 16);
      expect(w[6], ['get', 'w']);
      expect(w[7], 18);
      // Dashed lines share it.
      final dash = _json(MapOverlayStyle.dashLayerJson('k', [2, 1]))['paint'];
      expect((dash as Map)['line-width'], w);
    });

    test('casing 7/11/15 px and core 4/7/10 px at zoom 12/16/18, '
        'same colours; other lines keep a fixed width', () {
      final lines = RouteGradient.build('r', const [_from, _to]);
      final features =
          (_json(MapOverlayStyle.linesJson(lines))['features'] as List)
              .cast<Map>();
      final casing = features.singleWhere(
        (f) => f['properties']['id'] == 'r_casing',
      )['properties'];
      expect([casing['w12'], casing['w'], casing['w18']], [7.0, 11, 15.0]);
      final core = features.firstWhere(
        (f) => f['properties']['id'] == 'r_core_0',
      )['properties'];
      expect([core['w12'], core['w'], core['w18']], [4.0, 7, 10.0]);

      final plain =
          (_json(
                        MapOverlayStyle.linesJson([
                          const Polyline(
                            polylineId: PolylineId('alt'),
                            points: [_from, _to],
                            color: Color(0xFF000000),
                            width: 6,
                          ),
                        ]),
                      )['features']
                      as List)
                  .single['properties']
              as Map;
      expect(plain.containsKey('w12'), isFalse);
      expect(plain.containsKey('w18'), isFalse);
    });
  });

  group('polyline6', () {
    test('round-trips at precision 6', () {
      final pts = const [
        LatLng(49.895123, -97.138456),
        LatLng(49.895124, -97.138457),
        LatLng(-33.868820, 151.209296),
        LatLng(0, 0),
      ];
      final enc = PolylineCodec.encode(pts);
      final back = PolylineCodec.decode(enc);
      expect(back, hasLength(pts.length));
      for (var i = 0; i < pts.length; i++) {
        expect(back[i].latitude, closeTo(pts[i].latitude, 1e-6));
        expect(back[i].longitude, closeTo(pts[i].longitude, 1e-6));
      }
    });

    test('precision 5 matches Google\'s reference polyline', () {
      const pts = [
        LatLng(38.5, -120.2),
        LatLng(40.7, -120.95),
        LatLng(43.252, -126.453),
      ];
      expect(
        PolylineCodec.encode(pts, precision: 5),
        '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
      );
      // And the same line at precision 6 decodes to the same points.
      final six = PolylineCodec.decode(PolylineCodec.encode(pts));
      expect(six.last.longitude, closeTo(-126.453, 1e-9));
    });
  });
}
