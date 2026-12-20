// Car Cancel ride / End trip early (from roomi khan's 8e4a4b6): the reason
// travels as the call's argument, the reply is null on success or a String
// the car shows, and a ride is only cancelled before it starts / ended early
// after it starts. Also pins that the car's Go Offline no longer touches the
// vehicle's active flag.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/ride_completion.dart';
import 'package:riden_driver_app/services/car_bridge.dart';

class _FakeAuth extends GetxController implements AuthController {
  @override
  // ignore: overridden_fields
  var isOnline = true.obs;
  @override
  // ignore: overridden_fields
  var token = ''.obs; // signed out: HosApi.endDuty makes no request
  @override
  Future<void> setOnlineStatus(bool online) async => isOnline.value = online;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeBooking extends GetxController implements BookingController {
  final _b = Rxn<BookingModel>();
  final calls = <String>[];
  String? cancelError;
  bool endOk = true;
  @override
  Rxn<BookingModel> get rxCurrentBooking => _b;
  @override
  BookingModel? get currentBooking => _b.value;
  @override
  final Rxn<RideCompletion> lastCompletion = Rxn<RideCompletion>();
  @override
  Future<String?> cancelRide(
    String rideId,
    String reason, {
    String? reasonCode,
  }) async {
    calls.add('cancel:$rideId:$reason');
    return cancelError;
  }

  @override
  Future<bool> endRideEarly(String rideId, String reason) async {
    calls.add('endEarly:$rideId:$reason');
    return endOk;
  }

  @override
  void stopAutoAssignPolling() => calls.add('stopPolling');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

BookingModel _ride(String status) =>
    BookingModel.fromJson(<String, dynamic>{'id': 'r1', 'status': status});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('riden/car');
  late _FakeBooking booking;
  late _FakeAuth auth;
  late CarBridgeService bridge;
  final cancelled = <String>[];
  final endedEarly = <String>[];

  Future<Object?> native(String method, [Object? args]) async {
    const codec = StandardMethodCodec();
    final reply = await TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .handlePlatformMessage(
            'riden/car', codec.encodeMethodCall(MethodCall(method, args)), (_) {});
    return reply == null ? null : codec.decodeEnvelope(reply);
  }

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (c) async => null);
    auth = Get.put<AuthController>(_FakeAuth()) as _FakeAuth;
    booking = Get.put<BookingController>(_FakeBooking()) as _FakeBooking;
    bridge = Get.put(CarBridgeService());
    cancelled.clear();
    endedEarly.clear();
    CarBridgeService.onCarCancelled = cancelled.add;
    CarBridgeService.onCarEndedEarly = endedEarly.add;
  });

  tearDown(() {
    bridge.onClose();
    CarBridgeService.onCarCancelled = null;
    CarBridgeService.onCarEndedEarly = null;
    Get.reset();
  });

  test('cancel before the trip starts: sent with the reason, null reply',
      () async {
    booking.rxCurrentBooking.value = _ride('driver_assigned');
    expect(await native('cancelRide', 'Vehicle breakdown'), isNull);
    expect(booking.calls, ['cancel:r1:Vehicle breakdown']);
    expect(cancelled, ['r1']);
    expect(bridge.actions.actionNotice, '');
  });

  test('a refused cancel replies the reason and keeps the phone on the ride',
      () async {
    booking.rxCurrentBooking.value = _ride('driver_arrived');
    booking.cancelError = 'Ride already started';
    expect(await native('cancelRide', 'Other'), 'Ride already started');
    expect(cancelled, isEmpty);
    expect(bridge.actions.actionNotice, 'Ride already started');
  });

  test('a started trip is never cancelled from the car', () async {
    booking.rxCurrentBooking.value = _ride('started');
    expect(await native('cancelRide', 'Other'), isA<String>());
    expect(booking.calls, isEmpty);
  });

  test('end trip early after the start: reason sent, phone follows', () async {
    booking.rxCurrentBooking.value = _ride('started');
    expect(await native('endTripEarly', 'Passenger request'), isNull);
    expect(booking.calls, ['endEarly:r1:Passenger request']);
    expect(endedEarly, ['r1']);
  });

  test('end early before the start is refused without a call', () async {
    booking.rxCurrentBooking.value = _ride('driver_assigned');
    expect(await native('endTripEarly', 'Emergency'), isA<String>());
    expect(booking.calls, isEmpty);
  });

  test('a failed end early replies a message', () async {
    booking.rxCurrentBooking.value = _ride('started');
    booking.endOk = false;
    expect(await native('endTripEarly', 'Emergency'), isA<String>());
    expect(endedEarly, isEmpty);
  });

  test('no ride: both reply a message', () async {
    expect(await native('cancelRide', 'Other'), isA<String>());
    expect(await native('endTripEarly', 'Other'), isA<String>());
  });

  test('a missing reason is sent as Other', () {
    expect(CarBridgeService.reasonArg(null), 'Other');
    expect(CarBridgeService.reasonArg('  '), 'Other');
    expect(CarBridgeService.reasonArg('Emergency'), 'Emergency');
  });

  test('Go Offline from the car: online flag + polling only, no vehicle call',
      () async {
    // No VehicleController is registered: a deactivate call would throw.
    expect(await native('goOffline'), isTrue);
    expect(auth.isOnline.value, isFalse);
    expect(booking.calls, ['stopPolling']);
  });

  test('car state offers Cancel before the start and End early after', () {
    Map<String, dynamic> s(String st) => CarBridgeService.carState(
        online: true, booking: _ride(st), status: st);
    expect(s('driver_assigned')['canCancel'], isTrue);
    expect(s('driver_assigned')['canEndEarly'], isFalse);
    expect(s('driver_arrived')['canCancel'], isTrue);
    expect(s('started')['canCancel'], isFalse);
    expect(s('started')['canEndEarly'], isTrue);
    expect(s('requested')['canCancel'], isFalse);
    expect(s('completed')['canEndEarly'], isFalse);
  });
}
