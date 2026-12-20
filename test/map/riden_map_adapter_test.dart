import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:riden_driver_app/map/map_overlay_style.dart';
import 'package:riden_driver_app/map/riden_map.dart';
import 'package:riden_driver_app/services/mapbox_web_service.dart';

Map<String, dynamic> _json(String s) => jsonDecode(s) as Map<String, dynamic>;

void main() {
  group('map types', () {
    test('LatLng compares by value and clamps like Google did', () {
      expect(const LatLng(49.1, -123.2), const LatLng(49.1, -123.2));
      expect(const LatLng(95, 0).latitude, 90);
      expect(const LatLng(0, 190).longitude, closeTo(-170, 1e-9));
      expect(const LatLng(1, 2).hashCode, LatLng(1, 2.0 + 0).hashCode);
    });

    test('a marker set holds one marker per id', () {
      final set = {
        const Marker(markerId: MarkerId('a'), position: LatLng(1, 1)),
        const Marker(markerId: MarkerId('a'), position: LatLng(2, 2)),
      };
      expect(set.length, 1);
    });
  });

  group('overlay GeoJSON', () {
    final icon = MapIcon.bytes(Uint8List(0), width: 40, height: 60);
    Size sizeOf(MapIcon _) => const Size(40, 60);

    test('the car badge turns with the map; pins face the screen', () {
      const car = Marker(
        markerId: MarkerId('driver_car'),
        rotation: 135,
        rotateWithMap: true,
      );
      const pin = Marker(markerId: MarkerId('pickup'));
      expect(MapOverlayStyle.groupOf(car), 'mv');
      expect(MapOverlayStyle.groupOf(pin), 'vp');
      expect(
        _json(MapOverlayStyle.markerLayerJson('mv'))['layout'],
        containsPair('icon-rotation-alignment', 'map'),
      );
      expect(
        _json(MapOverlayStyle.markerLayerJson('mv'))['layout'],
        containsPair('icon-pitch-alignment', 'viewport'),
      );
      expect(
        _json(MapOverlayStyle.markerLayerJson('vp'))['layout'],
        containsPair('icon-rotation-alignment', 'viewport'),
      );
    });

    test('a marker anchor becomes an offset from the icon centre', () {
      final m = Marker(
        markerId: const MarkerId('pin'),
        position: const LatLng(49.0, -97.0),
        icon: icon,
        anchor: const Offset(0.5, 1.0), // tip at the bottom
        rotation: 30,
        zIndexInt: 3,
      );
      final f =
          (_json(MapOverlayStyle.markersJson([m], sizeOf))['features'] as List)
              .single;
      expect(f['geometry']['coordinates'], [-97.0, 49.0]);
      final p = f['properties'];
      expect(p['icon'], icon.id);
      expect(p['off'], [0.0, -30.0]);
      expect(p['rot'], 30);
      expect(p['z'], 3);
    });

    test('hidden markers and short lines are left out', () {
      const hidden = Marker(markerId: MarkerId('x'), visible: false);
      expect(
        _json(MapOverlayStyle.markersJson([hidden], sizeOf))['features'],
        isEmpty,
      );
      const oneDot = Polyline(
        polylineId: PolylineId('l'),
        points: [LatLng(1, 1)],
      );
      expect(_json(MapOverlayStyle.linesJson([oneDot]))['features'], isEmpty);
    });

    test('dash patterns are converted to line widths', () {
      final dashed = Polyline(
        polylineId: const PolylineId('to_pickup'),
        points: const [LatLng(1, 1), LatLng(1, 2)],
        color: const Color(0xFFFFA726),
        width: 5,
        patterns: [PatternItem.dash(20), PatternItem.gap(10)],
      );
      expect(MapOverlayStyle.dashArray(dashed), [4.0, 2.0]);
      final f = (_json(MapOverlayStyle.linesJson([dashed]))['features'] as List)
          .single;
      expect(f['properties']['dash'], MapOverlayStyle.dashKey([4, 2]));
      expect(f['properties']['color'], 'rgba(255,167,38,1.000)');
    });

    test('a circle is a closed ring at its radius in metres', () {
      const centre = LatLng(49.8951, -97.1384);
      final ring = MapOverlayStyle.circleRing(centre, 500);
      expect(ring.first, ring.last);
      for (final p in ring) {
        final d = Geolocator.distanceBetween(
          centre.latitude,
          centre.longitude,
          p.latitude,
          p.longitude,
        );
        expect(d, closeTo(500, 2));
      }
    });

    test('heat weights are scaled to the heaviest point', () {
      final h = Heatmap(
        data: const [
          WeightedLatLng(LatLng(1, 1), weight: 4),
          WeightedLatLng(LatLng(1, 2), weight: 1),
        ],
        gradient: const HeatmapGradient([
          HeatmapGradientColor(Color(0xFF19E617), 0.15),
          HeatmapGradientColor(Color(0xFFFF2419), 1.0),
        ]),
      );
      final features = _json(MapOverlayStyle.heatJson(h))['features'] as List;
      expect(features.map((f) => f['properties']['w']), [1.0, 0.25]);
      expect(MapOverlayStyle.heatJson(null), MapOverlayStyle.emptyCollection);
    });

    test('lines and fills render at full brightness under night light', () {
      for (final spec in [
        MapOverlayStyle.lineLayerJson(),
        MapOverlayStyle.fillStrokeLayerJson(),
      ]) {
        final layer = _json(spec);
        expect(layer['slot'], 'middle');
        expect(layer['paint']['line-emissive-strength'], 1);
      }
      expect(_json(MapOverlayStyle.fillLayerJson())['slot'], 'middle');
    });
  });

  testWidgets('without a Mapbox token the map is a plain placeholder', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RidenMap(
            initialCameraPosition: CameraPosition(
              target: LatLng(49.28, -123.12),
              zoom: 15,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Map unavailable'), findsOneWidget);
  });

  group('MapboxWebService', () {
    test('no token: nothing is sent', () async {
      var calls = 0;
      final svc = MapboxWebService(
        client: MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
        accessToken: '',
      );
      expect(await svc.suggest('x', sessionToken: 's'), isEmpty);
      expect(await svc.reverse(1, 2), isNull);
      expect(calls, 0);
    });

    test('reverse geocode reads address and an area title', () async {
      late Uri sent;
      final svc = MapboxWebService(
        client: MockClient((req) async {
          sent = req.url;
          return http.Response(
            jsonEncode({
              'features': [
                {
                  'geometry': {
                    'coordinates': [-123.12, 49.28],
                  },
                  'properties': {
                    'name': '800 Robson St',
                    'full_address': '800 Robson St, Vancouver, BC, Canada',
                    'context': {
                      'street': {'name': 'Robson Street'},
                      'neighborhood': {'name': 'Downtown'},
                      'place': {'name': 'Vancouver'},
                    },
                  },
                },
              ],
            }),
            200,
          );
        }),
        accessToken: 'pk.test',
      );
      final place = await svc.reverse(49.28, -123.12);
      expect(sent.path, '/search/geocode/v6/reverse');
      expect(sent.queryParameters['latitude'], '49.28');
      expect(place!.address, '800 Robson St, Vancouver, BC, Canada');
      expect(place.title, 'Downtown');
      expect(place.lat, 49.28);
    });

    test('session tokens are v4 UUIDs', () {
      final t = MapboxWebService.newSessionToken();
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(t),
        isTrue,
      );
      expect(MapboxWebService.newSessionToken(), isNot(t));
    });
  });
}
