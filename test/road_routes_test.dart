// Every road route the driver app draws: Mapbox first, then OSRM, and an OSRM
// answer that moved a point off its map is refused (lib/services/road_routes.dart).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/place_nav_controller.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:riden_driver_app/services/road_routes.dart';

import 'support/device_harness.dart';

const _from = LatLng(51.15, -114.26);
const _to = LatLng(50.90, -113.93);

Map<String, Object> _answer({
  double duration = 600,
  double distance = 9000,
  List<double>? snapM,
  String code = 'Ok',
}) => {
  'code': code,
  'routes': [
    if (code == 'Ok')
      {
        'duration': duration,
        'distance': distance,
        'geometry': {
          'coordinates': [
            [-114.26, 51.15],
            [-114.10, 51.02],
            [-113.93, 50.90],
          ],
        },
        'legs': const [],
      },
  ],
  if (snapM != null)
    'waypoints': [
      for (final m in snapM)
        {
          'distance': m,
          'location': [-114.26, 51.15],
        },
    ],
};

bool _isMapbox(http.Request r) => r.url.host == 'api.mapbox.com';

void main() {
  late Wire wire;

  setUp(() {
    wire = Wire();
    MapboxConfig.enableForTests();
  });
  tearDown(MapboxConfig.disableForTests);

  Future<T> serve<T>(
    FutureOr<http.Response> Function(http.Request) mapbox,
    FutureOr<http.Response> Function(http.Request) osrm,
    Future<T> Function() body,
  ) => withServer(
    wire,
    (r) async => _isMapbox(r) ? await mapbox(r) : await osrm(r),
    body,
  );

  int mapboxCalls() => wire.requests.where(_isMapbox).length;
  int osrmCalls() => wire.requests.where((r) => !_isMapbox(r)).length;

  http.Response down(http.Request _) => json({'message': 'down'}, 503);

  test('Mapbox answers: used, OSRM never asked', () async {
    final o = await serve(
      (_) => json(_answer(duration: 900, distance: 12000)),
      down,
      () => RoadRoutes.fetch(origin: _from, destination: _to),
    );
    expect(o!.fastest.durationS, 900);
    expect(o.fastest.distanceM, 12000);
    expect(mapboxCalls(), 1);
    expect(osrmCalls(), 0);
  });

  test(
    'Mapbox down: OSRM, when its points are near the ones asked for',
    () async {
      final o = await serve(
        down,
        (_) => json(_answer(snapM: [3, 767])),
        () => RoadRoutes.fetch(origin: _from, destination: _to),
      );
      expect(o!.fastest.distanceM, 9000);
      expect(mapboxCalls(), 1);
      expect(osrmCalls(), 1);
    },
  );

  for (final snap in const [
    [87300.0, 86700.0],
    [12.0, 43200.0],
    [43200.0, 12.0],
    [12.0, 1000.1],
  ]) {
    test('Mapbox down and OSRM off its map ($snap m): no route', () async {
      final o = await serve(
        down,
        (_) => json(_answer(distance: 3600, duration: 510, snapM: snap)),
        () => RoadRoutes.fetch(origin: _from, destination: _to),
      );
      expect(o, isNull);
    });
  }

  test(
    'an OSRM answer exactly at the limit, or without waypoints, is used',
    () async {
      for (final snap in [
        [1000.0, 1000.0],
        null,
      ]) {
        final o = await serve(
          down,
          (_) => json(_answer(snapM: snap)),
          () => RoadRoutes.fetch(origin: _from, destination: _to),
        );
        expect(o, isNotNull);
      }
    },
  );

  test(
    'the limit is for OSRM only: Mapbox reaches a far-off-road driver',
    () async {
      final o = await serve(
        (_) => json(_answer(snapM: [2500, 10])),
        down,
        () => RoadRoutes.fetch(origin: _from, destination: _to),
      );
      expect(o, isNotNull);
      expect(osrmCalls(), 0);
    },
  );

  test(
    'Mapbox cannot honour the heading: one plain Mapbox retry, not OSRM',
    () async {
      final o = await serve(
        (r) => r.url.query.contains('bearings')
            ? json(_answer(code: 'NoSegment'))
            : json(_answer(duration: 700)),
        down,
        () => RoadRoutes.fetch(origin: _from, destination: _to, heading: 90),
      );
      expect(o!.fastest.durationS, 700);
      expect(mapboxCalls(), 2);
      expect(osrmCalls(), 0);
    },
  );

  test('an unreadable Mapbox answer falls through to OSRM', () async {
    final o = await serve(
      (_) => json({
        'code': 'Ok',
        'routes': [
          {
            'duration': 'soon',
            'distance': {},
            'geometry': {
              'coordinates': [
                [1, 2],
                [3, 4],
              ],
            },
          },
        ],
      }),
      (_) => json(_answer(snapM: [5, 5])),
      () => RoadRoutes.fetch(origin: _from, destination: _to),
    );
    expect(o!.fastest.distanceM, 9000);
  });

  test('no token: OSRM only', () async {
    MapboxConfig.disableForTests();
    final o = await serve(
      down,
      (_) => json(_answer(snapM: [5, 5])),
      () => RoadRoutes.fetch(origin: _from, destination: _to),
    );
    expect(o, isNotNull);
    expect(mapboxCalls(), 0);
  });

  test('a stale request stops before asking the next server', () async {
    var stale = false;
    final o = await serve(
      (r) {
        stale = true;
        return json({'message': 'down'}, 503);
      },
      (_) => json(_answer(snapM: [5, 5])),
      () => RoadRoutes.fetch(
        origin: _from,
        destination: _to,
        isStale: () => stale,
      ),
    );
    expect(o, isNull);
    expect(osrmCalls(), 0);
  });

  test('a plain request carries no U-turn options or alternatives, '
      'but still arrives at the curb', () async {
    await serve(
      (_) => json(_answer()),
      down,
      () => RoadRoutes.fetch(origin: _from, destination: _to, smart: false),
    );
    final q = wire.requests.single.url.query;
    expect(q, isNot(contains('alternatives')));
    expect(q, isNot(contains('bearings')));
    expect(q, contains('approaches=unrestricted;curb'));
  });

  test(
    'a failed request is never logged with its URL (token, position)',
    () async {
      final lines = <String>[];
      final was = debugPrint;
      debugPrint = (String? m, {int? wrapWidth}) => lines.add(m ?? '');
      try {
        await serve(
          (r) => throw http.ClientException('refused', r.url),
          (r) => throw http.ClientException('refused', r.url),
          () => RoadRoutes.fetch(origin: _from, destination: _to),
        );
      } finally {
        debugPrint = was;
      }
      expect(mapboxCalls() + osrmCalls(), 2);
      final all = lines.join('\n');
      expect(all, isNot(contains('access_token')));
      expect(all, isNot(contains('api.mapbox.com')));
      expect(all, isNot(contains('51.15')));
      expect(all, isNot(contains('-114.26')));
    },
  );

  group('demand-map navigation', () {
    test('uses the Mapbox route', () async {
      final r = await serve(
        (_) => json(_answer(duration: 900, distance: 12000)),
        down,
        () => PlaceNavController.fetchRoadRoute(_from, _to),
      );
      expect(r!.distanceM, 12000);
      expect(r.durationS, 900);
      expect(r.points, hasLength(3));
    });

    test(
      'off the OSRM map with Mapbox down: no route, not a wrong one',
      () async {
        final r = await serve(
          down,
          (_) => json(_answer(snapM: [87300, 86700])),
          () => PlaceNavController.fetchRoadRoute(_from, _to),
        );
        expect(r, isNull);
      },
    );
  });
}
