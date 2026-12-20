// P2 (auth & session) regressions, from the QA repros
// (qa-bug-hunt/repros/P2__auth_session_test.dart). Each test asserts the
// correct behaviour and failed on origin/main c0e2f35.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart' show MediaQueryData, Size;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/session_secrets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/device_harness.dart';

class _FakeUser implements User {
  @override
  String get uid => 'firebase-uid-1';
  @override
  String? get displayName => null;
  @override
  String? get email => null;
  @override
  String? get photoURL => null;
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async =>
      'fb-id-token';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeCred implements UserCredential {
  @override
  User? get user => _FakeUser();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _me = {'id': '64f000000000000000000001', 'first_name': 'A'};

void main() {
  installFakeSecureStorage();
  Get.testMode = true;
  late Wire wire;

  setUp(() {
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
    Get.reset();
    wire = Wire();
    FCMService.tokenReader = () async => null;
    FCMService.tokenDeleter = () async {};
  });
  tearDown(() async {
    RidenSnackbar.debugSink = null;
    Get.delete<AuthController>(force: true);
    await ArsbTelemetryService.I.stop();
  });

  http.Response common(http.Request r) {
    final p = r.url.path;
    if (p == '/users/me') return json(_me);
    if (p == '/auth/logout') return json({'message': 'ok'});
    if (p == '/auth/login' || p == '/otp/verify') {
      return json({'access_token': 'acc-2', 'refresh_token': 'ref-2'});
    }
    return json({'detail': 'nope'}, 404);
  }

  test(
    'P2-01 logout must keep the install device_id (trusted-device skip)',
    () async {
      resetDeviceState({
        'is_logged_in': true,
        'auth_token': 'acc-1',
        'riden_device_id': 'trusted-install-id',
      });
      final auth = Get.put(AuthController());
      await auth.ready;
      await withServer(wire, common, () async {
        await auth.logout(showSnackbar: false);
        await auth.login(email: 'a@example.com', password: 'pw');
      });
      final body = wire.bodyOf(wire.to('POST /auth/login').single);
      expect(body['device_id'], 'trusted-install-id');
    },
  );

  test(
    'P2-02 a refresh that lands after logout must not resurrect the session',
    () async {
      resetDeviceState({'is_logged_in': true, 'auth_token': 'acc-1'});
      fakeKeychain[SessionSecrets.refreshToken] = 'ref-1';
      final auth = Get.put(AuthController());
      await auth.ready;
      final gate = Completer<void>();
      final seen = Completer<void>();
      await withServer(
        wire,
        (r) async {
          if (r.url.path == '/auth/refresh') {
            if (!seen.isCompleted) seen.complete();
            await gate.future;
            return json({
              'access_token': 'acc-NEW',
              'refresh_token': 'ref-NEW',
            });
          }
          return common(r);
        },
        () async {
          final refreshing = auth.refreshToken();
          await seen.future;
          await auth.logout(showSnackbar: false);
          gate.complete();
          await refreshing;
        },
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        {
          'memory': auth.token.value,
          'prefs': prefs.getString('auth_token'),
          'keychainRefresh': fakeKeychain[SessionSecrets.refreshToken],
        },
        {'memory': '', 'prefs': null, 'keychainRefresh': null},
      );
    },
  );

  test(
    'P2-03 phone sign-in must ask for the driver side (role: driver)',
    () async {
      resetDeviceState();
      final auth = Get.put(AuthController());
      await auth.ready;
      await withServer(wire, common, () async {
        await auth.exchangePhoneForBackendSession(
          _FakeCred(),
          '+12045550100',
          'login',
        );
      });
      final body = wire.bodyOf(wire.to('POST /otp/verify').single);
      expect(body['role'], 'driver');
    },
  );

  test(
    'phone sign-in reports a plain-text API failure as a server error',
    () async {
      resetDeviceState();
      final auth = Get.put(AuthController());
      final errors = <String>[];
      RidenSnackbar.debugSink = (kind, title, message) {
        if (kind == 'error') errors.add('$title|$message');
      };

      final ok = await withServer(
        wire,
        (request) {
          if (request.url.path == '/otp/verify') {
            return http.Response('upstream error', 503);
          }
          return common(request);
        },
        () => auth.exchangePhoneForBackendSession(
          _FakeCred(),
          '+12045550100',
          'login',
        ),
      );

      expect(ok, isFalse);
      expect(errors, hasLength(1));
      expect(errors.single, startsWith('Server error (503)|'));
      expect(errors.single, isNot(contains('Connection error')));
    },
  );

  test(
    'P2-04 phone sign-in registers the FCM token with the backend',
    () async {
      resetDeviceState();
      FCMService.tokenReader = () async => 'fcm-1';
      final auth = Get.put(AuthController());
      await auth.ready;
      await withServer(
        wire,
        (r) {
          if (r.url.path == '/notifications/device-token') {
            return json({'ok': true});
          }
          return common(r);
        },
        () async {
          await auth.exchangePhoneForBackendSession(
            _FakeCred(),
            '+12045550100',
            'login',
          );
          // Registration is fire-and-forget: let it run.
          for (var i = 0; i < 20; i++) {
            if (wire.to('POST /notifications/device-token').isNotEmpty) break;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        },
      );
      final regs = wire.to('POST /notifications/device-token');
      expect(regs, hasLength(1));
      expect(wire.bodyOf(regs.single)['token'], 'fcm-1');
      expect(regs.single.headers['Authorization'], 'Bearer acc-2');
    },
  );

  test(
    'P2-07 password change with no saved password signs out cleanly',
    () async {
      // A phone/social session: no saved password for the silent re-login.
      resetDeviceState({'is_logged_in': true, 'auth_token': 'acc-1'});
      fakeKeychain[SessionSecrets.refreshToken] = 'ref-1';
      final auth = Get.put(AuthController());
      await auth.ready;
      var ok = false;
      await withServer(
        wire,
        (r) {
          if (r.url.path.endsWith('/change-password')) {
            return json({'message': 'Password changed'});
          }
          return common(r);
        },
        () async {
          ok = await auth.changePassword(
            currentPassword: 'old-pw-1',
            newPassword: 'new-pw-12',
          );
        },
      );
      final prefs = await SharedPreferences.getInstance();
      expect(ok, isTrue);
      expect(
        {
          'memory': auth.token.value,
          'prefs': prefs.getString('auth_token'),
          'keychainRefresh': fakeKeychain[SessionSecrets.refreshToken],
        },
        {'memory': '', 'prefs': null, 'keychainRefresh': null},
      );
    },
  );
}
