// QA 2026-12-15 (P4-2): during the trip, ONE live fix within 30 m of the drop-off pin
// (driving past it on the far side of a divided road, an overpass, the block
// before the final U-turn) cancels TrackingService's GPS stream for the rest of
// the ride. Every later fix is lost: the driver's car + follow camera freeze,
// nothing more is posted to the ride's location endpoint (rider map freezes).
// Now the pass only unlocks Drop Off (reachedDropoff) and tracking goes on.
import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/device_harness.dart';

const _start = LatLng(49.2800, -123.1200);
const _drop = LatLng(49.2830, -123.1200); // ~330 m north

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
      'duration': 120,
      'distance': 400,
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
    'passing near the drop-off does not end live tracking mid-trip',
    () async {
      fakeKeychain.clear();
      SharedPreferences.setMockInitialValues({
        'is_logged_in': true,
        'auth_token': 'access.token.value',
        'refresh_token': 'refresh-1',
        'user_id': 'driver-1',
      });
      Get.reset();
      // No real socket: the repro never touches the network.
      DriverSocketService.connector = (url, {headers}) async =>
          throw const SocketException('offline');
      final geo = _FakeGeo();
      GeolocatorPlatform.instance = geo;
      MapboxConfig.enableForTests();
      final tracking = Get.put(TrackingService());
      final wire = Wire();
      final ride = BookingModel.fromJson(<String, dynamic>{
        'id': 'ride-1',
        'status': 'started',
        'pickup': {'lat': _start.latitude, 'lng': _start.longitude},
        'dropoff': {'lat': _drop.latitude, 'lng': _drop.longitude},
        'pickup_lat': _start.latitude,
        'pickup_lng': _start.longitude,
        'dropoff_lat': _drop.latitude,
        'dropoff_lng': _drop.longitude,
      });
      late int postsAfterPass;
      await withServer(
        wire,
        (r) {
          if (r.url.host == 'api.mapbox.com') {
            return json(_route(_start, _drop));
          }
          return json({'ok': true});
        },
        () async {
          Get.put(AuthController());
          await Get.find<AuthController>().ready;
          await tracking.startDropoff(resume: ride);
          expect(tracking.currentPhase, 'EN_ROUTE_DROPOFF');
          expect(geo.fixes.hasListener, isTrue);

          // Drives past the pin on the other carriageway, 20 m away.
          geo.fixes.add(_pos(const LatLng(49.2830, -123.11975)));
          await pumpEventQueue(times: 20);
          postsAfterPass = wire.requests
              .where((r) => r.method == 'POST')
              .length;
          // ...and keeps driving 200 m on to the U-turn.
          await Future<void>.delayed(const Duration(seconds: 4));
          geo.fixes.add(_pos(const LatLng(49.2848, -123.11975)));
          await pumpEventQueue(times: 20);
        },
      );
      addTearDown(() {
        tracking.stopTracking();
        MapboxConfig.disableForTests();
        Get.reset();
      });
      expect(ride.dropoffLat, _drop.latitude, reason: 'fixture sanity');
      expect(
        tracking.currentLat.value,
        49.2848,
        reason: 'the live position stopped updating after the pass-by fix',
      );
      expect(
        wire.requests.where((r) => r.method == 'POST').length,
        greaterThan(postsAfterPass),
        reason: 'no ride location posted after the pass-by',
      );
      expect(
        tracking.reachedDropoff.value,
        isTrue,
        reason: 'passing within 30 m still unlocks Drop Off Complete',
      );
      expect(tracking.currentPhase, 'EN_ROUTE_DROPOFF');
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );
}
