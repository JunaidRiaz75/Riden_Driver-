// P4-04: passing within 30 m of the final destination while a ride stop is
// still pending ends the trip's GPS stream (phase COMPLETED, Drop Off
// Complete unlocks, location posts stop) even though the stop is not done.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
// ignore: depend_on_referenced_packages
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/tracking_service.dart';

import '../support/device_harness.dart';

class FakeGeo extends GeolocatorPlatform {
  final ctl = StreamController<Position>.broadcast();
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) => ctl.stream;
  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async => fix(49.2700, -123.1000);
}

Position fix(double lat, double lng) => Position(
    latitude: lat, longitude: lng, timestamp: DateTime.now(), accuracy: 5,
    altitude: 0, altitudeAccuracy: 0, heading: 90, headingAccuracy: 0,
    speed: 12, speedAccuracy: 0);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  installFakeSecureStorage();
  Get.testMode = true;

  test('a pending stop keeps the trip leg alive past the destination', () async {
    resetDeviceState();
    Get.reset();
    final geo = FakeGeo();
    GeolocatorPlatform.instance = geo;
    final tracking = Get.put(TrackingService());
    final booking = BookingModel.fromJson({
      'id': 'ride-1', 'pickup_lat': 49.2600, 'pickup_lng': -123.0900,
      'dropoff_lat': 49.2800, 'dropoff_lng': -123.1200,
      // Stop lies beyond the destination: the car passes the destination first.
      'stops': [{'lat': 49.2900, 'lng': -123.1400, 'status': 'pending'}],
    });
    await withServer(Wire(), (_) => json({'detail': 'nope'}, 404), () async {
      // Route draw fails offline (snackbar needs ScreenUtil); the GPS leg is armed first.
      try { await tracking.startDropoff(resume: booking); } catch (_) {}
      geo.ctl.add(fix(49.2700, -123.1000)); // far from everything
      await pumpEventQueue();
      geo.ctl.add(fix(49.28001, -123.12001)); // drives past the destination
      await pumpEventQueue();
    });
    final phase = tracking.phase.value;
    tracking.stopTracking();
    expect(phase, 'EN_ROUTE_DROPOFF', reason: 'stop still pending');
  });
}
