// QA 2026-12-15 (P4-1): while the car glides (driving), every 50 ms car tick notifies
// MapCacheService listeners; CarBridgeService._onDriverMoved then calls _push()
// each tick (moved >= 25 m, >= 3 s since the last push), and _push() restarts
// the shared 150 ms debounce. The debounce never elapses, so NO state reaches
// the car (CarPlay / Android Auto) while driving - not the position, and not a
// new offer either.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/offer_window.dart';
import 'package:riden_driver_app/models/ride_completion.dart';
import 'package:riden_driver_app/services/car_bridge.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';

class _FakeAuth extends GetxController implements AuthController {
  @override
  // ignore: overridden_fields
  var isOnline = true.obs;
  @override
  // ignore: overridden_fields
  var token = ''.obs;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeBooking extends GetxController implements BookingController {
  final _b = Rxn<BookingModel>();
  @override
  Rxn<BookingModel> get rxCurrentBooking => _b;
  @override
  BookingModel? get currentBooking => _b.value;
  @override
  final Rxn<RideCompletion> lastCompletion = Rxn<RideCompletion>();
  @override
  final OfferWindows offerWindows = OfferWindows();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  MapboxConfig.disableForTests();
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('riden/car');

  test(
    'car state still reaches the car while the driver is driving',
    () async {
      final pushed = <Map>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (c) async {
            if (c.method == 'state') pushed.add(c.arguments as Map);
            return null;
          });
      Get.put<AuthController>(_FakeAuth());
      final booking =
          Get.put<BookingController>(_FakeBooking()) as _FakeBooking;
      final bridge = Get.put(CarBridgeService());
      final cache = MapCacheService();
      addTearDown(() {
        cache.stopCarAnimation();
        bridge.onClose();
        Get.reset();
      });

      // Driving east at ~15 m/s, one fix a second (the live GPS glide).
      var lng = -97.1600;
      const lat = 49.8875;
      await cache.glideCarToExactLocation(
        const LatLng(lat, -97.1600),
        heading: 90,
        speedMps: 15,
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
      pushed.clear(); // start pushes are done

      for (var s = 0; s < 6; s++) {
        lng += 0.00021; // ~15 m
        await cache.glideCarToExactLocation(
          LatLng(lat, lng),
          heading: 90,
          speedMps: 15,
        );
        if (s == 3) {
          // A new offer arrives mid-drive.
          booking.rxCurrentBooking.value = BookingModel.fromJson(
            <String, dynamic>{'id': 'offer1', 'status': 'requested'},
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 950));
      }
      expect(cache.isCarGliding, isTrue, reason: 'still driving');
      expect(
        pushed,
        isNotEmpty,
        reason:
            '6 s of driving ~90 m (and a new offer) sent nothing to the car',
      );
      expect(
        pushed.last['hasRequest'],
        isTrue,
        reason: 'the offer never reached the car screen',
      );
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  test(
    'control: once the glide stops, the held-back state is pushed',
    () async {
      final pushed = <Map>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (c) async {
            if (c.method == 'state') pushed.add(c.arguments as Map);
            return null;
          });
      Get.put<AuthController>(_FakeAuth());
      final booking =
          Get.put<BookingController>(_FakeBooking()) as _FakeBooking;
      final bridge = Get.put(CarBridgeService());
      final cache = MapCacheService();
      addTearDown(() {
        cache.stopCarAnimation();
        bridge.onClose();
        Get.reset();
      });
      cache.stopCarAnimation();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      pushed.clear();
      booking.rxCurrentBooking.value = BookingModel.fromJson(<String, dynamic>{
        'id': 'offer2',
        'status': 'requested',
      });
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(pushed, isNotEmpty);
      expect(pushed.last['hasRequest'], isTrue);
    },
  );
}
