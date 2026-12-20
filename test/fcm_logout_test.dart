// Logging out must unhook the phone from the driver's pushes (lost-item chat
// text, passenger SOS alerts, ride offers): POST /fcm/unregister with the
// device's token while the session is still valid, then delete the FCM token
// locally once the saved session is gone. Best effort — it may never fail or
// stall the logout.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Wire wire;
  late List<String> events; // order in which things happened
  late bool unregisterFails;

  FutureOr<http.Response> respond(http.Request r) {
    if (r.url.path.endsWith('/fcm/unregister')) {
      events.add('unregister');
      return unregisterFails ? json({'detail': 'down'}, 500) : json({'success': true, 'removed': 1});
    }
    if (r.url.path.endsWith('/auth/logout')) {
      events.add('server-logout');
      return json({'success': true});
    }
    return json({'detail': 'nope'}, 404);
  }

  setUp(() {
    wire = Wire();
    events = [];
    unregisterFails = false;
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'refresh_token': 'refresh-1',
      'user_id': 'driver-1',
    });
    Get.reset();
    FCMService.tokenReader = () async => 'fcm-token-1';
    FCMService.tokenDeleter = () async {
      final prefs = await SharedPreferences.getInstance();
      events.add('delete-token(session ${prefs.getString('auth_token') == null ? 'wiped' : 'still stored'})');
    };
  });

  tearDown(() async {
    Get.delete<AuthController>(force: true);
    await ArsbTelemetryService.I.stop();
    FCMService.tokenReader = null;
    FCMService.tokenDeleter = null;
  });

  Future<AuthController> signedIn() async {
    final auth = Get.put(AuthController());
    await auth.ready;
    return auth;
  }

  test('the endpoint is POST /fcm/unregister on the API root', () {
    expect(ApiConstants.fcmUnregisterEndpoint, endsWith('/fcm/unregister'));
    expect(ApiConstants.fcmUnregisterEndpoint, isNot(contains('/auth/')));
  });

  test('logout unregisters this phone\'s token with the driver\'s own access token', () async {
    await withServer(wire, respond, () async {
      final auth = await signedIn();
      await auth.logout(showSnackbar: false);
    });

    final calls = wire.to('POST /fcm/unregister');
    expect(calls, hasLength(1));
    expect(calls.single.headers['Authorization'], 'Bearer access.token.value');
    expect(wire.bodyOf(calls.single), {'token': 'fcm-token-1'});
  });

  test('the local FCM token is deleted last, after the saved session is wiped', () async {
    await withServer(wire, respond, () async {
      final auth = await signedIn();
      await auth.logout(showSnackbar: false);
      // A token FCM hands out right after deleteToken() is registered by
      // FCMService._sendToken with whatever session is still stored — so the
      // session must already be gone.
      expect(events.last, 'delete-token(session wiped)');
      expect(events, contains('unregister'));
      expect(events.indexOf('unregister'), lessThan(events.length - 1));
    });
  });

  test('a backend that refuses (or is down) does not fail the logout', () async {
    unregisterFails = true;
    await withServer(wire, respond, () async {
      final auth = await signedIn();
      await auth.logout(showSnackbar: false);
      expect(auth.isLoggedIn.value, isFalse);
      expect(events.last, 'delete-token(session wiped)', reason: 'the local token is still dropped');
    });
    expect(wire.stray, isEmpty);
  });

  test('no FCM token on the device means no request, and still a clean logout', () async {
    FCMService.tokenReader = () async => null;
    await withServer(wire, respond, () async {
      final auth = await signedIn();
      await auth.logout(showSnackbar: false);
      expect(auth.isLoggedIn.value, isFalse);
    });
    expect(wire.to('POST /fcm/unregister'), isEmpty);
  });

  test('FCM itself throwing (Firebase not configured) does not fail the logout', () async {
    FCMService.tokenReader = () async => throw StateError('no Firebase app');
    FCMService.tokenDeleter = () async => throw StateError('no Firebase app');
    await withServer(wire, respond, () async {
      final auth = await signedIn();
      await auth.logout(showSnackbar: false);
      expect(auth.isLoggedIn.value, isFalse);
    });
    expect(wire.stray, isEmpty);
  });

  test('a signed-out session (no access token) sends nothing', () async {
    SharedPreferences.setMockInitialValues({});
    await withServer(wire, respond, () async {
      final auth = await signedIn();
      await auth.logout(showSnackbar: false);
    });
    expect(wire.to('POST /fcm/unregister'), isEmpty);
  });

  test('a hung FCM does not hold the logout, and telemetry is already stopped', () async {
    FCMService.tokenReader = () => Completer<String?>().future; // never answers
    await withServer(wire, respond, () async {
      final auth = await signedIn();
      final done = auth.logout(showSnackbar: false);
      expect(ArsbTelemetryService.I.active, isFalse);
      await done.timeout(const Duration(seconds: 10)); // bounded: ~2 s read timeout
      expect(auth.isLoggedIn.value, isFalse);
    });
    expect(wire.to('POST /fcm/unregister'), isEmpty);
  });
}
