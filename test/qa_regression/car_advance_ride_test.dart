// QA repro (read-only hunt): car Arrived / Start / Complete do not bring the
// phone (tracking, polling, ride state) along.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/ride_completion.dart';
import 'package:riden_driver_app/services/car_bridge.dart';
import 'package:riden_driver_app/services/tracking_service.dart';

class _FakeAuth extends GetxController implements AuthController {
  @override
  // ignore: overridden_fields
  var isOnline = true.obs;
  @override
  // ignore: overridden_fields
  var token = ''.obs;
  @override
  Future<void> setOnlineStatus(bool online) async => isOnline.value = online;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeBooking extends GetxController implements BookingController {
  final _b = Rxn<BookingModel>();
  final calls = <String>[];
  Completer<bool>? arrivedGate;
  bool arrivedInFlight = false;
  @override
  Rxn<BookingModel> get rxCurrentBooking => _b;
  @override
  BookingModel? get currentBooking => _b.value;
  @override
  final Rxn<RideCompletion> lastCompletion = Rxn<RideCompletion>();
  @override
  Future<bool> arrivedRide(String id) async {
    // Mirrors _updateRideStatus's in-flight guard: a duplicate is dropped
    // with `false` while the first call is still out.
    if (arrivedInFlight) return false;
    arrivedInFlight = true;
    final ok = await (arrivedGate?.future ?? Future.value(true));
    arrivedInFlight = false;
    return ok;
  }

  Completer<bool>? startGate;
  int startCalls = 0;
  @override
  Future<bool> startRide(String id, {bool silent = false, bool canAsk = true}) async {
    startCalls++;
    return startGate?.future ?? true;
  }

  @override
  Future<bool> completeRideFastApi(String id, {bool canAsk = true}) async {
    calls.add('complete');
    lastCompletion.value = RideCompletion.fromBody(id, const {});
    return true;
  }

  @override
  void startAutoAssignPolling() => calls.add('startPolling');
  @override
  void stopAutoAssignPolling() => calls.add('stopPolling');
  @override
  void clearCompletedRideState() => calls.add('clearCompleted');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeTracking extends GetxService implements TrackingService {
  final calls = <String>[];
  // The phone's TrackingService only leaves the pickup leg in startDropoff().
  var _dropoff = false;
  @override
  ({LatLng point, String label})? get currentTarget => _dropoff
      ? (point: const LatLng(49.30, -123.30), label: 'drop-off')
      : (point: const LatLng(49.10, -123.10), label: 'pickup');
  @override
  Future<void> startDropoff({BookingModel? resume}) async {
    calls.add('startDropoff');
    _dropoff = true;
  }

  @override
  void stopTracking() => calls.add('stopTracking');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

BookingModel _ride(String status) => BookingModel.fromJson(<String, dynamic>{
      'id': 'r1',
      'status': status,
      'pickup_lat': 49.10,
      'pickup_lng': -123.10,
      'dropoff_lat': 49.30,
      'dropoff_lng': -123.30,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('riden/car');
  late _FakeBooking booking;
  late _FakeTracking tracking;
  late CarBridgeService bridge;

  Future<Object?> native(String method, [Object? args]) async {
    const codec = StandardMethodCodec();
    final reply = await TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .handlePlatformMessage('riden/car',
            codec.encodeMethodCall(MethodCall(method, args)), (_) {});
    return reply == null ? null : codec.decodeEnvelope(reply);
  }

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (c) async => null);
    Get.put<AuthController>(_FakeAuth());
    booking = Get.put<BookingController>(_FakeBooking()) as _FakeBooking;
    tracking = Get.put<TrackingService>(_FakeTracking()) as _FakeTracking;
    bridge = Get.put(CarBridgeService());
  });

  tearDown(() {
    CarBridgeService.onCarStarted = null;
    CarBridgeService.onCarCompleted = null;
    bridge.onClose();
    Get.reset();
  });

  test('after the car starts the trip, Navigate goes to the drop-off',
      () async {
    booking.rxCurrentBooking.value = _ride('driver_arrived');
    expect(await native('advanceRide'), true); // Start Ride from the car
    final t = await native('navigate') as Map;
    expect(t['label'], 'drop-off');
    expect(t['lat'], 49.30);
  });

  test('car Complete stops tracking, clears the ride and resumes polling',
      () async {
    booking.rxCurrentBooking.value = _ride('started');
    expect(await native('advanceRide'), true); // Complete Ride from the car
    expect(tracking.calls, contains('stopTracking'));
    expect(booking.calls, contains('clearCompleted'));
    expect(booking.calls, contains('startPolling'));
  });

  test('a duplicate Arrived tap does not leave "Check your phone" behind',
      () async {
    booking.rxCurrentBooking.value = _ride('driver_assigned');
    booking.arrivedGate = Completer<bool>();
    final first = native('advanceRide');
    await Future<void>.delayed(Duration.zero);
    expect(await native('advanceRide'), false); // the duplicate tap
    booking.arrivedGate!.complete(true);
    expect(await first, true);
    expect(bridge.actions.actionNotice, '');
  });

  test('a mounted HomeScreen handles the car steps through the hooks',
      () async {
    final seen = <String>[];
    CarBridgeService.onCarStarted = (id) => seen.add('started:$id');
    CarBridgeService.onCarCompleted = (id) => seen.add('completed:$id');
    booking.rxCurrentBooking.value = _ride('driver_arrived');
    expect(await native('advanceRide'), true);
    booking.rxCurrentBooking.value = _ride('started');
    expect(await native('advanceRide'), true);
    expect(seen, ['started:r1', 'completed:r1']);
    // The hooks own the phone-side work: the bridge did none of it itself.
    expect(tracking.calls, isEmpty);
    expect(booking.calls, isNot(contains('clearCompleted')));
  });

  test('a duplicate tap does not stack a second request', () async {
    booking.rxCurrentBooking.value = _ride('driver_arrived');
    final gate = Completer<bool>();
    booking.startGate = gate;
    final first = native('advanceRide');
    await Future<void>.delayed(Duration.zero);
    expect(await native('advanceRide'), false);
    gate.complete(true);
    expect(await first, true);
    expect(booking.startCalls, 1);
  });
}
