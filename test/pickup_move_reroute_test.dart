// Part D: when the rider accepts the driver's spot (`pickup_moved`), the
// pickup leg ends at the new point: the navigation target moves, the route
// is redrawn from the car, and the shared-route posting sends the new
// `to_pickup` leg straight away (a new target, not a throttled reroute).
// After the trip started nothing changes.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:riden_driver_app/services/shared_route_sync.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';

const _origin = LatLng(49.28, -123.12);
const _pickup = LatLng(49.2821, -123.1181);
const _moved = LatLng(49.2824, -123.1176);

Map<String, Object> _answer(LatLng to) => {
  'code': 'Ok',
  'routes': [
    {
      'duration': 300,
      'distance': 2700,
      'geometry': {
        'coordinates': [
          [_origin.longitude, _origin.latitude],
          [-123.1190, 49.2810],
          [to.longitude, to.latitude],
        ],
      },
      'legs': [
        {
          'steps': const [],
          'annotation': {
            'congestion': ['low', 'low'],
          },
        },
      ],
    },
  ],
  'waypoints': [
    {
      'location': [_origin.longitude, _origin.latitude],
    },
    {
      'location': [to.longitude, to.latitude],
    },
  ],
};

void main() {
  setUpAll(installFakeSecureStorage);
  late Wire wire;
  late TrackingService tracking;
  late List<Map<String, dynamic>> shared;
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
    shared = [];
    MapboxConfig.enableForTests();
    SharedRouteSync.I = SharedRouteSync(
      enabled: () => true,
      poster: (Uri u, {Object? body}) async {
        shared.add(jsonDecode(body as String) as Map<String, dynamic>);
        return http.Response('', 204);
      },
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

  Future<void> run(Future<void> Function() body) => withServer(
    wire,
    (r) {
      if (r.url.host == 'api.mapbox.com') {
        // The route goes to whatever point was asked for (last coordinate).
        final coords = r.url.pathSegments.last.split(';').last.split(',');
        return json(
          _answer(LatLng(double.parse(coords[1]), double.parse(coords[0]))),
        );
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

  test('moved pickup: new target, redrawn and shared at once', () async {
    await run(() async {
      await tracking.debugDrawPickupLeg('ride-9', _origin, _pickup);
      await pumpEventQueue(times: 20);
      tracking.debugSetCurrentPosition(_origin);
      await tracking.movePickup(_moved);
    });
    expect(tracking.pickupTarget, [_moved.latitude, _moved.longitude]);
    expect(shared, hasLength(2), reason: 'a new leg is not throttled');
    expect(shared.every((b) => b['leg'] == 'to_pickup'), isTrue);
  });

  test('after the trip started the pickup stays put', () async {
    await run(() async {
      await tracking.debugDrawPickupLeg('ride-9', _origin, _pickup);
      tracking.phase.value = 'EN_ROUTE_DROPOFF';
      await tracking.movePickup(_moved);
    });
    expect(tracking.pickupTarget, [_pickup.latitude, _pickup.longitude]);
  });
}
