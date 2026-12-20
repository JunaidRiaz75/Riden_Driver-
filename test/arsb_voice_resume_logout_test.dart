// The two halves of ARSB supervision travel together: telemetry to M-01 and the
// voice check-in channel to M-02.
//
// A ride resumed after the app was killed must bring BOTH back (the resume
// paths only call _startArsbTelemetry, which also opens the voice channel), and
// signing out must end BOTH: the telemetry timer / GPS stream / socket, and the
// check-in socket plus the consent answer that belongs to that driver.
//
// Voice consent is answered "no" here, so the channel stops at awaitingConsent
// and no real socket is ever opened.
//
// The voice channel ships dark (FeatureFlags.arsbVoiceCheckin): these tests run
// with it ON, except the one that proves a plain build never touches it.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Rig rig;
  late Wire wire;
  late String liveStatus;

  final consentPath = Uri.parse(ApiConstants.voiceConsentEndpoint).path;

  FutureOr<http.Response> respond(http.Request r) {
    final path = r.url.path;
    if (path.endsWith('/driver-rides/ride-1/live')) {
      return json({
        'ride': {'id': 'ride-1', 'status': liveStatus},
      });
    }
    if (path == consentPath) return json({'given': false});
    if (path.endsWith('/auth/logout') || path.endsWith('/fcm/unregister')) {
      return json({'success': true});
    }
    return json({'detail': 'nope'}, 404);
  }

  setUp(() {
    rig = Rig()..install();
    wire = Wire();
    liveStatus = 'started';
    fakeKeychain.clear();
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'refresh_token': 'refresh-1',
      'user_id': 'driver-1',
      'active_ride_id': 'ride-1',
    });
    Get.reset();
    FeatureFlags.arsbVoiceCheckin = true;
    FCMService.tokenReader = () async => 'fcm-token-1';
    FCMService.tokenDeleter = () async {};
  });

  tearDown(() async {
    Get.delete<BookingController>(force: true);
    Get.delete<AuthController>(force: true);
    await ArsbTelemetryService.I.stop();
    await ArsbWsService.I.disconnect();
    ArsbVoiceConsentService.I.clear();
    uninstallArsbSeams();
    FeatureFlags.resetForTests();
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

  test('a live ride resumed after a restart brings back telemetry AND the voice channel', () async {
    await withServer(wire, respond, () async {
      final booking = await boot();
      await booking.checkMissedCancellation();
      await pumpEventQueue(times: 40);

      expect(ArsbTelemetryService.I.debugRideId, 'ride-1');
      expect(rig.openSockets, 1);
      expect(ArsbWsService.I.activeRideId.value, 'ride-1');
      expect(ArsbWsService.I.state.value, ArsbWsState.awaitingConsent);
      expect(wire.to('GET $consentPath'), isNotEmpty, reason: 'consent is re-read when the ride resumes');
    });
    expect(wire.stray, isEmpty);
  });

  test('flag off (the default): a resumed ride brings back telemetry only, no consent request, no voice socket', () async {
    FeatureFlags.arsbVoiceCheckin = false;
    await withServer(wire, respond, () async {
      final booking = await boot();
      await booking.checkMissedCancellation();
      await pumpEventQueue(times: 40);

      expect(ArsbTelemetryService.I.debugRideId, 'ride-1', reason: 'telemetry is not behind the flag');
      expect(rig.openSockets, 1);
      expect(ArsbWsService.I.activeRideId.value, isNull);
      expect(ArsbWsService.I.state.value, ArsbWsState.idle);
      expect(wire.to('GET $consentPath'), isEmpty, reason: 'no extra request per ride');
    });
    expect(wire.stray, isEmpty);
  });

  test('a ride that finished while the app was closed brings back neither', () async {
    await withServer(wire, respond, () async {
      liveStatus = 'completed';
      final booking = await boot();
      await booking.checkMissedCancellation();
      await pumpEventQueue(times: 40);

      expect(ArsbTelemetryService.I.active, isFalse);
      expect(ArsbWsService.I.activeRideId.value, isNull);
      expect(ArsbWsService.I.state.value, ArsbWsState.idle);
    });
    expect(wire.stray, isEmpty);
  });

  test('logout ends telemetry and the voice session (channel closed, consent forgotten)', () async {
    await withServer(wire, respond, () async {
      final booking = await boot();
      await booking.checkMissedCancellation();
      await pumpEventQueue(times: 40);
      await ArsbVoiceConsentService.I.refresh();
      expect(ArsbWsService.I.activeRideId.value, 'ride-1');
      expect(ArsbVoiceConsentService.I.current.value, isNotNull);

      await Get.find<AuthController>().logout(showSnackbar: false);
      await pumpEventQueue(times: 20);

      expect(ArsbTelemetryService.I.active, isFalse);
      expect(rig.liveTimers, 0);
      expect(rig.openSockets, 0);
      expect(ArsbWsService.I.state.value, ArsbWsState.idle);
      expect(ArsbWsService.I.activeRideId.value, isNull);
      expect(ArsbVoiceConsentService.I.current.value, isNull);
    });
  });
}
