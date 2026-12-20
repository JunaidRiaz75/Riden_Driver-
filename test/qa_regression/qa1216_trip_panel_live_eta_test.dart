// Live sim ride 2026-12-16: during the trip the panel stayed on the first
// route's "15 mins left · 7.0 km" for the whole drive. startDropoff() ->
// _beginMovePhase() -> _cleanup() cancels the live-metrics refresh, and only
// startPickup() ever started it, so the server's live ETA (and the route
// progress fallback) was never read on the drop-off leg.
import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/device_harness.dart';

const _start = LatLng(49.2800, -123.1200);
const _drop = LatLng(49.2830, -123.1200);

Position _pos(LatLng p) => Position(
  latitude: p.latitude,
  longitude: p.longitude,
  timestamp: DateTime.now(),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 10,
  speedAccuracy: 0,
);

class _FakeGeo extends GeolocatorPlatform {
  final fixes = StreamController<Position>.broadcast();
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.always;
  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => _pos(_start);
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      fixes.stream;
}

Map<String, Object> _route(LatLng from, LatLng to) => {
  'code': 'Ok',
  'routes': [
    {
      'duration': 900, // the drawn route: 15 min, 7.0 km
      'distance': 7000,
      'geometry': {
        'coordinates': [
          [from.longitude, from.latitude],
          [to.longitude, to.latitude],
        ],
      },
      'legs': [
        {'steps': const []},
      ],
    },
  ],
  'waypoints': [
    {
      'location': [from.longitude, from.latitude],
    },
    {
      'location': [to.longitude, to.latitude],
    },
  ],
};

void main() {
  MapboxConfig.disableForTests();
  setUpAll(installFakeSecureStorage);

  test(
    'the trip panel follows the live ETA on the drop-off leg',
    () async {
      fakeKeychain.clear();
      SharedPreferences.setMockInitialValues({
        'is_logged_in': true,
        'auth_token': 'access.token.value',
        'refresh_token': 'refresh-1',
        'user_id': 'driver-1',
      });
      Get.reset();
      DriverSocketService.connector = (url, {headers}) async =>
          throw const SocketException('offline');
      GeolocatorPlatform.instance = _FakeGeo();
      MapboxConfig.enableForTests();
      final tracking = Get.put(TrackingService());
      final wire = Wire();
      final ride = BookingModel.fromJson(<String, dynamic>{
        'id': 'ride-1',
        'status': 'started',
        'pickup_lat': _start.latitude,
        'pickup_lng': _start.longitude,
        'dropoff_lat': _drop.latitude,
        'dropoff_lng': _drop.longitude,
      });
      var polls = 0;
      await withServer(
        wire,
        (r) {
          if (r.url.host == 'api.mapbox.com') {
            return json(_route(_start, _drop));
          }
          if (r.url.toString() ==
              ApiConstants.driverLiveRideEndpoint('ride-1')) {
            polls++;
            // The car is getting closer: 6 min / 2.5 km, then 4 / 1.6.
            return json({
              'eta': polls == 1
                  ? {'minutes': 6, 'distance_km': 2.5}
                  : {'minutes': 4, 'distance_km': 1.6},
            });
          }
          return json({'ok': true});
        },
        () async {
          Get.put(AuthController());
          await Get.find<AuthController>().ready;
          await tracking.startDropoff(resume: ride);
          await pumpEventQueue(times: 50);
          expect(
            polls,
            greaterThan(0),
            reason: 'the drop-off leg never read the live ETA',
          );
          expect(tracking.routeDurationMin.value, 6);
          expect(tracking.routeDistanceKm.value, 2.5);

          // ...and keeps reading it as the car drives on.
          await Future<void>.delayed(const Duration(seconds: 9));
          await pumpEventQueue(times: 20);
          expect(tracking.routeDurationMin.value, 4);
          expect(tracking.routeDistanceKm.value, 1.6);
        },
      );
      addTearDown(() {
        tracking.stopTracking();
        MapboxConfig.disableForTests();
        Get.reset();
      });
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );
}
