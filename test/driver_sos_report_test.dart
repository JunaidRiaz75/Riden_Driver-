// The emergency button tells Riden, not only 911: with no ride on screen it
// reports through POST /sos/report as the signed-in driver; the server path
// pages dispatchers. Same boot as drive_report_gate_test.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/device_harness.dart';
import 'support/fake_timers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Wire wire;
  final sosPath = Uri.parse(ApiConstants.sosReportEndpoint).path;
  var sosStatus = 200;

  final newSosPath = Uri.parse(ApiConstants.driverSosEndpoint).path;

  http.Response respond(http.Request r) {
    if (r.url.path == sosPath) {
      return json({'success': true, 'incident_id': 'i1'}, sosStatus);
    }
    if (r.url.path == newSosPath) {
      return json({
        'success': true,
        'incident_id': 'i2',
        'incident': {'id': 'i2', 'status': 'open', 'can_cancel': true},
      }, 201);
    }
    return json({'detail': 'nope'}, 404);
  }

  setUp(() {
    Rig().install();
    wire = Wire();
    sosStatus = 200;
    fakeKeychain.clear();
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'refresh_token': 'refresh-1',
      'user_id': 'driver-1',
    });
    Get.reset();
    FCMService.tokenReader = () async => 'fcm-token-1';
    FCMService.tokenDeleter = () async {};
  });

  tearDown(() async {
    Get.delete<BookingController>(force: true);
    Get.delete<AuthController>(force: true);
    await ArsbTelemetryService.I.stop();
    await ArsbWsService.I.disconnect();
    uninstallArsbSeams();
    FCMService.tokenReader = null;
    FCMService.tokenDeleter = null;
  });

  Future<BookingController> boot() async {
    Get.put(AuthController());
    await Get.find<AuthController>().ready;
    final booking = Get.put(BookingController());
    await pumpEventQueue(times: 40);
    return booking;
  }

  test('no ride on screen: reports to /sos/report and says Riden was told',
      () async {
    await withServer(wire, respond, () async {
      final booking = await boot();
      expect(await booking.reportDriverSos(), isTrue);
    });
    final sent = wire.to('POST $sosPath');
    expect(sent, hasLength(1));
    expect(jsonDecode(sent.single.body)['reason'], 'Emergency button');
  });

  test('DriverSos goes out signed in, as the driver, through authedPost',
      () async {
    final timers = FakeTimers();
    final sos = DriverSos(
      timers: timers.create,
      locate: ({required bool fresh}) async => null,
      emergencyNumber: () async => '911',
      dialer: (_) async => true,
      observeLifecycle: false,
    );
    await withServer(wire, respond, () async {
      await boot();
      sos.begin(source: SosSource.appButton, silent: true);
      for (var i = 0; i < DriverSos.countdownSeconds; i++) {
        timers.fireDelay(const Duration(seconds: 1));
      }
      await pumpEventQueue(times: 40);
    });
    final sent = wire.to('POST $newSosPath').single;
    expect(sent.headers['Authorization'], 'Bearer access.token.value');
    final body = jsonDecode(sent.body) as Map<String, dynamic>;
    expect(body.containsKey('ride_id'), isFalse, reason: 'no ride on screen');
    expect(body['source'], 'app_button');
    expect(sos.phase, SosPhase.alerted);
    sos.endSession();
  });

  test('a refused report returns false (the 911 call is never blocked)',
      () async {
    sosStatus = 500;
    await withServer(wire, respond, () async {
      final booking = await boot();
      expect(await booking.reportDriverSos(), isFalse);
    });
  });
}
