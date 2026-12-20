import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/tracking_service.dart';

import 'support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(installFakeSecureStorage);

  setUp(() {
    resetDeviceState({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'user_id': 'driver-1',
    });
    Get.reset();
  });

  tearDown(() {
    Get.delete<TrackingService>(force: true);
    Get.delete<AuthController>(force: true);
  });

  test('uses server ETA values when their source is estimate', () async {
    final wire = Wire();
    await withServer(
      wire,
      (request) async {
        if (request.url.toString() ==
            ApiConstants.driverLiveRideEndpoint('ride-1')) {
          return json({
            'data': {
              'eta': {'source': 'estimate', 'minutes': 22, 'distance_km': 7.5},
            },
          });
        }
        if (request.url.toString() ==
            ApiConstants.trackingDriverLocationEndpoint) {
          return json({'ok': true});
        }
        return json({'message': 'not found'}, 404);
      },
      () async {
        final auth = Get.put(AuthController());
        await auth.ready;
        auth.token.value = 'access.token.value';
        final tracking = Get.put(TrackingService());

        await tracking.debugRefreshLiveMetrics(
          rideId: 'ride-1',
          position: const LatLng(33.4484, -112.0740),
          target: const LatLng(33.4560, -112.0660),
        );
        expect(tracking.routeDurationMin.value, 22);
        expect(tracking.routeDistanceKm.value, 7.5);
      },
    );

    final liveRequests = wire.requests
        .where(
          (request) =>
              request.url.toString() ==
              ApiConstants.driverLiveRideEndpoint('ride-1'),
        )
        .toList();
    expect(liveRequests, hasLength(1));
    expect(
      liveRequests.single.url.toString(),
      ApiConstants.driverLiveRideEndpoint('ride-1'),
    );
    expect(
      wire.requests.where(
        (request) =>
            request.url.host == 'api.mapbox.com' ||
            request.url.path.contains('/route/v1/'),
      ),
      isEmpty,
    );
  });
}
