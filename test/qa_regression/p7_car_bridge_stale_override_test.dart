// P7 repro: CarBridgeService's per-ride status override never yields to a
// newer server status, so after one car tap the car surface is stuck a step
// behind once the phone advances the ride.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/ride_completion.dart';
import 'package:riden_driver_app/services/car_bridge.dart';

class FakeAuth extends GetxController implements AuthController {
  @override
  // ignore: overridden_fields
  var isOnline = true.obs;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeBooking extends GetxController implements BookingController {
  final _b = Rxn<BookingModel>();
  final calls = <String>[];
  @override
  Rxn<BookingModel> get rxCurrentBooking => _b;
  @override
  BookingModel? get currentBooking => _b.value;
  @override
  final Rxn<RideCompletion> lastCompletion = Rxn<RideCompletion>();
  @override
  Future<bool> arrivedRide(String id) async { calls.add('arrived'); return true; }
  @override
  Future<bool> startRide(String id, {bool silent = false, bool canAsk = true}) async { calls.add('start'); return true; }
  @override
  Future<bool> completeRideFastApi(String id, {bool canAsk = true}) async { calls.add('complete'); return true; }
  @override
  void clearCompletedRideState() {}
  @override
  void startAutoAssignPolling() {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeVehicle extends GetxController implements VehicleController {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

BookingModel ride(String status, [String id = 'r1']) =>
    BookingModel.fromJson(<String, dynamic>{'id': id, 'status': status});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('riden/car');
  final pushed = <Map>[];

  Future<Object?> nativeCalls(String method) async {
    final codec = const StandardMethodCodec();
    final reply = await TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .handlePlatformMessage('riden/car',
            codec.encodeMethodCall(MethodCall(method)), (_) {});
    return reply == null ? null : codec.decodeEnvelope(reply);
  }

  test('car advanceRide follows the server once the phone moved the ride on',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'state') pushed.add(c.arguments as Map);
      return null;
    });
    Get.put<AuthController>(FakeAuth());
    final booking = Get.put<BookingController>(FakeBooking()) as FakeBooking;
    Get.put<VehicleController>(FakeVehicle());
    final bridge = Get.put(CarBridgeService());

    booking.rxCurrentBooking.value = ride('driver_assigned');
    await nativeCalls('advanceRide'); // car: "Arrived at pickup"
    expect(booking.calls, ['arrived']);

    // Driver taps Start Trip on the PHONE; the poller now reports 'started'.
    booking.rxCurrentBooking.value = ride('started');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(pushed.last['nextAction'], 'Complete trip',
        reason: 'car row should follow the server status after the phone advanced');

    await nativeCalls('advanceRide'); // car: next step
    expect(booking.calls.last, 'complete',
        reason: 'a started ride must be completed, not started again');
    bridge.onClose();
  });

  test('a ride the passenger cancelled is not shown as active in the car',
      () async {
    final booking = Get.find<BookingController>() as FakeBooking;
    Get.put(CarBridgeService());
    booking.rxCurrentBooking.value = ride('driver_assigned', 'r2');
    await nativeCalls('advanceRide'); // override -> driver_arrived
    booking.rxCurrentBooking.value = ride('cancelled', 'r2'); // server: cancelled
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(pushed.last['hasActive'], isFalse,
        reason: 'status pushed: ${pushed.last['status']}');
  });

  test('preferredStatus: own transition only until the server catches up', () {
    String pick(String o, String s) =>
        CarBridgeService.preferredStatus(override: o, server: s);
    expect(pick('driver_arrived', 'driver_assigned'), 'driver_arrived');
    expect(pick('driver_arrived', 'driver_arrived'), 'driver_arrived');
    expect(pick('driver_arrived', 'started'), 'started');
    expect(pick('started', 'driver_arrived'), 'started');
    expect(pick('completed', 'started'), 'completed');
    expect(pick('started', 'cancelled'), 'cancelled');
    expect(pick('completed', 'cancelled'), 'cancelled');
  });
}
