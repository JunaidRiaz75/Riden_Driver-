// The drop-off leg when the road route stops short of the drop-off (YWG: an
// unnamed service road ~0.5 km from the departures curb): one bounded
// re-request (last point within 50 m, either side), the nearer answer kept,
// a dashed connector to the pin, and the leg's distance counted to the pin.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/shared_route_sync.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';

const _origin = LatLng(49.90, -97.20);
const _curb = LatLng(49.9117, -97.2338);
const _serviceRoad = LatLng(49.916236, -97.233832); // ~500 m short
const _nearCurb = LatLng(49.9119, -97.2337); // ~25 m short

Map<String, Object> _answer(LatLng end) => {
  'code': 'Ok',
  'routes': [
    {
      'duration': 600,
      'distance': 4000,
      'geometry': {
        'coordinates': [
          [_origin.longitude, _origin.latitude],
          [-97.22, 49.905],
          [end.longitude, end.latitude],
        ],
      },
      'legs': [
        {'steps': const []},
      ],
    },
  ],
  'waypoints': [
    {
      'location': [_origin.longitude, _origin.latitude],
    },
    {
      'location': [end.longitude, end.latitude],
    },
  ],
};

void main() {
  setUpAll(installFakeSecureStorage);
  late Wire wire;
  late TrackingService tracking;
  final original = SharedRouteSync.I;

  setUp(() {
    fakeKeychain.clear();
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'refresh_token': 'refresh-1',
      'user_id': 'driver-1',
    });
    Get.reset();
    wire = Wire();
    MapboxConfig.enableForTests();
    SharedRouteSync.I = SharedRouteSync(
      enabled: () => false,
      poster: (Uri u, {Object? body}) async => http.Response('', 204),
    );
    tracking = Get.put(TrackingService());
  });

  tearDown(() {
    tracking.stopTracking();
    Get.delete<TrackingService>(force: true);
    Get.delete<AuthController>(force: true);
    MapboxConfig.disableForTests();
    SharedRouteSync.I = original;
  });

  List<http.Request> routeCalls() =>
      wire.requests.where((r) => r.url.host == 'api.mapbox.com').toList();

  bool isBounded(http.Request r) =>
      (r.url.queryParameters['radiuses'] ?? '').endsWith(';50');

  /// Mapbox answers: the normal request ends at [normal], the bounded one at
  /// [bounded] (null: no route).
  Future<void> run(
    LatLng normal,
    LatLng? bounded,
    Future<void> Function() body,
  ) => withServer(
    wire,
    (r) {
      if (r.url.host == 'api.mapbox.com') {
        if (isBounded(r)) {
          return bounded == null
              ? json({'code': 'NoSegment', 'routes': []})
              : json(_answer(bounded));
        }
        return json(_answer(normal));
      }
      if (r.url.path.contains('/route/v1/')) {
        return json({'code': 'NoSegment', 'routes': []}); // OSRM fallback
      }
      return json({'traffic_aware': false});
    },
    () async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      await body();
      await pumpEventQueue(times: 20);
    },
  );

  Polyline? connector() => MapCacheService().cachedPolylines
      .where((p) => p.polylineId.value == TrackingService.endConnectorId)
      .firstOrNull;

  test('route ends 500 m short: one bounded retry, the nearer one kept', () async {
    await run(_serviceRoad, _nearCurb, () async {
      await tracking.debugDrawDropoffLeg('ride-1', _origin, _curb);
    });
    final calls = routeCalls();
    expect(calls, hasLength(2));
    expect(isBounded(calls[0]), isFalse);
    expect(calls[0].url.queryParameters['approaches'], 'unrestricted;curb');
    expect(isBounded(calls[1]), isTrue);
    expect(
      calls[1].url.queryParameters['approaches'],
      'unrestricted;unrestricted',
    );
    // The retry ends ~25 m from the curb: not short, no connector.
    expect(tracking.debugEndGap, isNull);
    expect(connector(), isNull);
  });

  test('the retry is no better: connector + distance to the pin', () async {
    await run(_serviceRoad, null, () async {
      await tracking.debugDrawDropoffLeg('ride-1', _origin, _curb);
    });
    final gap = tracking.debugEndGap;
    expect(gap, isNotNull);
    expect(gap!.meters, closeTo(504, 5));
    final line = connector();
    expect(line, isNotNull);
    expect(line!.points, [_serviceRoad, _curb]);
    expect(line.patterns, isNotEmpty, reason: 'dashed');
    // 4 km of road + ~0.5 km to the curb.
    expect(tracking.routeDistanceKm.value, closeTo(4.5, 0.01));
  });

  test('a reroute of the same leg does not retry again', () async {
    await run(_serviceRoad, null, () async {
      await tracking.debugDrawDropoffLeg('ride-1', _origin, _curb);
      await tracking.debugDrawDropoffLeg('ride-1', _origin, _curb);
    });
    final calls = routeCalls();
    // First draw: normal, then bounded (and its plain form after the
    // NoSegment answer); the redraw: normal only.
    expect(calls.where(isBounded), hasLength(2));
    expect(isBounded(calls.last), isFalse);
    expect(calls.where((r) => !isBounded(r)), hasLength(2));
    expect(tracking.debugEndGap, isNotNull);
  });

  test('when the bounded answer won, the redraw asks that way first', () async {
    await run(_serviceRoad, _nearCurb, () async {
      await tracking.debugDrawDropoffLeg('ride-1', _origin, _curb);
      await tracking.debugDrawDropoffLeg('ride-1', _origin, _curb);
    });
    final calls = routeCalls();
    expect(calls.map(isBounded).toList(), [false, true, true]);
    expect(tracking.debugEndGap, isNull);
  });

  test('a route that reaches the drop-off: no retry, no connector', () async {
    await run(_nearCurb, _nearCurb, () async {
      await tracking.debugDrawDropoffLeg('ride-1', _origin, _curb);
    });
    expect(routeCalls(), hasLength(1));
    expect(tracking.debugEndGap, isNull);
    expect(connector(), isNull);
    expect(tracking.routeDistanceKm.value, closeTo(4.0, 1e-9));
  });
}
