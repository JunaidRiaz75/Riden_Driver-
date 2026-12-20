// Sign-in steps the backend can ask for after POST /auth/login:
// - phone ({mfa_required, mfa_type:"phone_otp", mfa_token}, no tokens)
//   redeemed with a Firebase phone-auth token at POST /auth/verify-device;
// - email, offered alongside the phone challenge when mfa_email_available is
//   true: requested at POST /auth/send-device-email, then redeemed with the
//   emailed code at POST /auth/verify-device-email;
// - needs_driver_onboarding, finished at POST /auth/complete-driver-enrollment.
// HTTP is the scripted zone client from support/device_harness.dart.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show MediaQueryData, Size;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/auth/device_check_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/session_secrets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';

const _users = {
  'id': '64f000000000000000000001',
  'first_name': 'Amrit',
  'last_name': 'Singh',
  'email': 'amrit@example.com',
  'phone': '+12045550100',
  'is_verified': false,
};

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  late Wire wire;

  setUp(() {
    // RidenSnackbar sizes itself with ScreenUtil, which the app initialises
    // at start-up.
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
    resetDeviceState();
    Get.reset();
    wire = Wire();
  });

  group('profile name resolution', () {
    test('uses the Google account name for a generic backend profile', () {
      final profile = AuthController.resolveProfileName(
        firstName: 'New',
        lastName: 'User',
        fullName: 'New User',
        googleDisplayName: 'Alex Morgan',
      );

      expect(profile.fullName, 'Alex Morgan');
      expect(profile.firstName, 'Alex');
      expect(profile.lastName, 'Morgan');
    });

    test('keeps an established backend profile name', () {
      final profile = AuthController.resolveProfileName(
        firstName: 'Alex',
        lastName: 'Morgan',
        fullName: 'Alex Morgan',
        googleDisplayName: 'A. Morgan',
      );

      expect(profile.fullName, 'Alex Morgan');
      expect(profile.firstName, 'Alex');
      expect(profile.lastName, 'Morgan');
    });
  });

  group('email verification account binding', () {
    test(
      'uses the current profile email when no confirmed address is cached',
      () async {
        SharedPreferences.setMockInitialValues({
          'user_email': 'driver@example.com',
          'email_verified': true,
          'email_verified_purged_v2': true,
        });
        final auth = Get.put(AuthController());
        await auth.ready;

        expect(auth.isEmailVerifiedFor('DRIVER@example.com'), isTrue);

        auth.verifiedEmail.value = 'previous@example.com';
        expect(auth.isEmailVerifiedFor('driver@example.com'), isFalse);
      },
    );

    test(
      'does not carry a verified badge to a different Google email',
      () async {
        SharedPreferences.setMockInitialValues({
          'is_logged_in': true,
          'auth_token': 'access-1',
          'user_email': 'previous@example.com',
          'email_verified': true,
          'verified_email': 'previous@example.com',
          'email_verified_purged_v2': true,
        });
        final auth = Get.put(AuthController());
        await auth.ready;

        expect(auth.isEmailVerifiedFor('previous@example.com'), isTrue);
        expect(auth.isEmailVerifiedFor('new@example.com'), isFalse);

        await auth.saveUserData(
          id: '64f000000000000000000002',
          firstName: 'New',
          lastName: 'Driver',
          name: 'New Driver',
          email: 'new@example.com',
          phone: '+12045550101',
          avatar: '',
          authToken: 'access-2',
        );

        expect(auth.emailVerified.value, isFalse);
        expect(auth.verifiedEmail.value, isEmpty);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('email_verified'), isFalse);
        expect(prefs.getString('verified_email'), isNull);
      },
    );
  });

  /// Default answers for the calls a finished sign-in makes afterwards.
  http.Response? common(http.Request req) {
    final p = req.url.path;
    if (p == '/users/me') return json(_users);
    if (p == '/driver-rides/rating') return json({'average_rating': 0});
    if (p == '/auth/logout' || p == '/fcm/unregister') {
      return json({'success': true});
    }
    return null;
  }

  Future<T> run<T>(
    http.Response? Function(http.Request req) respond,
    Future<T> Function() body,
  ) => withServer(
    wire,
    (req) => respond(req) ?? common(req) ?? json({'detail': 'nope'}, 404),
    body,
  );

  group('device step-up on POST /auth/login', () {
    http.Response? challenge(http.Request req) => req.url.path == '/auth/login'
        ? json({
            'access_token': null,
            'refresh_token': null,
            'token_type': 'bearer',
            'mfa_required': true,
            'mfa_type': 'phone_otp',
            'mfa_token': 'mfa.jwt',
            'needs_driver_onboarding': false,
          })
        : null;

    test('parks the challenge instead of failing, stores no session', () async {
      final auth = Get.put(AuthController());
      final ok = await run(
        challenge,
        () => auth.login(email: '+1 204 555 0100', password: 'pw'),
      );

      expect(ok, isFalse);
      final check = auth.pendingDeviceCheck.value;
      expect(check, isNotNull);
      expect(check!.mfaToken, 'mfa.jwt');
      // A phone identifier is the best guess for the SMS.
      expect(check.phoneHint, '+1 204 555 0100');
      expect(auth.isLoggedIn.value, isFalse);
      expect(auth.token.value, isEmpty);
      expect(fakeKeychain[SessionSecrets.legacySavedPassword], isNull);
      expect(wire.to('GET /users/me'), isEmpty);
    });

    test(
      'keeps the account number the server sends for the locked field',
      () async {
        final auth = Get.put(AuthController());
        await run(
          (req) => req.url.path == '/auth/login'
              ? json({
                  'mfa_required': true,
                  'mfa_type': 'phone_otp',
                  'mfa_token': 'mfa.jwt',
                  'mfa_phone': '+12045551234',
                  'mfa_phone_hint': '+1 ••• ••• 1234',
                })
              : null,
          () => auth.login(email: 'amrit@example.com', password: 'pw'),
        );
        final check = auth.pendingDeviceCheck.value!;
        expect(check.accountPhone, '+12045551234');
        expect(check.accountPhoneMasked, '+1 ••• ••• 1234');
        expect(check.emailAddress, 'amrit@example.com');
      },
    );

    test('mfa_phone forces phone as the default method', () async {
      final auth = Get.put(AuthController());
      await run(
        (req) => req.url.path == '/auth/login'
            ? json({
                'mfa_required': true,
                'mfa_methods': ['email_otp'],
                'mfa_token': 'mfa.jwt',
                'mfa_phone': '+12045551234',
              })
            : null,
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );
      expect(auth.pendingDeviceCheck.value!.mfaTypes, [
        'phone_otp',
        'email_otp',
      ]);
      expect(auth.pendingDeviceCheck.value!.accountPhone, '+12045551234');
    });

    test('empty MFA methods fall back to phone verification', () async {
      final auth = Get.put(AuthController());
      await run(
        (req) => req.url.path == '/auth/login'
            ? json({
                'mfa_required': true,
                'mfa_methods': <String>[],
                'mfa_token': 'mfa.jwt',
              })
            : null,
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );
      expect(auth.pendingDeviceCheck.value!.mfaTypes, ['phone_otp']);
    });

    test('an older server sends no number: nothing to lock', () async {
      final auth = Get.put(AuthController());
      await run(
        challenge,
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );
      expect(auth.pendingDeviceCheck.value!.accountPhone, isEmpty);
    });

    test(
      'a 202 challenge cannot establish a session even if tokens are present',
      () async {
        final auth = Get.put(AuthController());
        final ok = await run(
          (req) => req.url.path == '/auth/login'
              ? json({
                  'mfa_required': true,
                  'mfa_type': 'phone_otp',
                  'mfa_token': 'mfa.202',
                  'access_token': 'must-not-be-used',
                  'refresh_token': 'must-not-be-used',
                }, 202)
              : null,
          () => auth.login(email: 'amrit@example.com', password: 'pw'),
        );

        expect(ok, isFalse);
        expect(auth.pendingDeviceCheck.value?.mfaToken, 'mfa.202');
        expect(auth.isLoggedIn.value, isFalse);
        expect(auth.token.value, isEmpty);
        expect(fakeKeychain[SessionSecrets.accessToken], isNull);
        expect(wire.to('GET /users/me'), isEmpty);
        expect(await auth.ensureApprovedForOnline(), isFalse);
      },
    );

    test('verify-device redeems it and continues the normal sign-in', () async {
      final auth = Get.put(AuthController());
      await run(
        challenge,
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );
      expect(
        auth.pendingDeviceCheck.value?.phoneHint,
        isEmpty,
        reason: 'email identifier, nothing saved on this phone yet',
      );

      final ok = await run(
        (req) => req.url.path == '/auth/verify-device'
            ? json({
                'access_token': 'access-1',
                'refresh_token': 'refresh-1',
                'token_type': 'bearer',
                'mfa_required': false,
                'needs_driver_onboarding': false,
              })
            : null,
        () => auth.completeDeviceCheck('firebase-phone-id-token'),
      );

      expect(ok, isTrue);
      final body = wire.bodyOf(wire.to('POST /auth/verify-device').single);
      expect(body['mfa_token'], 'mfa.jwt');
      expect(body['id_token'], 'firebase-phone-id-token');
      expect(body['device_id'], isNotEmpty);
      expect(body['platform'], isNotEmpty);

      expect(auth.pendingDeviceCheck.value, isNull);
      expect(wire.to('POST /auth/send-device-email'), isEmpty);
      expect(auth.isLoggedIn.value, isTrue);
      expect(auth.token.value, 'access-1');
      expect(fakeKeychain[SessionSecrets.refreshToken], 'refresh-1');
      expect(fakeKeychain[SessionSecrets.accessToken], 'access-1');
      // The password (and identifier) are never kept on the device.
      expect(fakeKeychain[SessionSecrets.legacySavedIdentifier], isNull);
      expect(fakeKeychain[SessionSecrets.legacySavedPassword], isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('auth_token'), isNull);
      // Who the driver is comes from /users/me, never from the login body.
      expect(wire.to('GET /users/me'), hasLength(1));
      expect(auth.userId.value, _users['id']);
      expect(auth.userFirstName.value, 'Amrit');
      expect(auth.needsDriverOnboarding.value, isFalse);
    });

    test('a refused verification keeps the driver signed out', () async {
      final auth = Get.put(AuthController());
      await run(
        challenge,
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );
      final ok = await run(
        (req) => req.url.path == '/auth/verify-device'
            ? json({
                'detail': 'Verified phone number does not match this account.',
              }, 401)
            : null,
        () => auth.completeDeviceCheck('wrong-phone-token'),
      );

      expect(ok, isFalse);
      expect(auth.isLoggedIn.value, isFalse);
      expect(auth.token.value, isEmpty);
      // Still pending: the driver can go back and correct the number.
      expect(auth.pendingDeviceCheck.value?.mfaToken, 'mfa.jwt');
    });

    test('an unsupported step-up type is not parked', () async {
      final auth = Get.put(AuthController());
      final ok = await run(
        (req) => req.url.path == '/auth/login'
            ? json({'mfa_required': true, 'mfa_type': 'totp', 'mfa_token': 't'})
            : null,
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );
      expect(ok, isFalse);
      expect(auth.pendingDeviceCheck.value, isNull);
      expect(auth.isLoggedIn.value, isFalse);
    });

    test('parks an email challenge without creating a session', () async {
      final auth = Get.put(AuthController());
      final ok = await run(
        (req) => req.url.path == '/auth/login'
            ? json({
                'mfa_required': true,
                'mfa_methods': ['phone_otp', 'email_otp'],
                'mfa_token': 'email-mfa.jwt',
                'email_hint': 'a***@example.com',
              })
            : null,
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );

      expect(ok, isFalse);
      expect(auth.pendingDeviceCheck.value?.mfaTypes, [
        'phone_otp',
        'email_otp',
      ]);
      expect(auth.pendingDeviceCheck.value?.mfaToken, 'email-mfa.jwt');
      expect(auth.pendingDeviceCheck.value?.emailHint, 'a***@example.com');
      expect(auth.isLoggedIn.value, isFalse);
      expect(auth.token.value, isEmpty);
      expect(wire.to('GET /users/me'), isEmpty);
    });

    test(
      'adds email when the login response says email is available',
      () async {
        final auth = Get.put(AuthController());
        final ok = await run(
          (req) => req.url.path == '/auth/login'
              ? json({
                  'mfa_required': true,
                  'mfa_type': 'phone_otp',
                  'mfa_email_available': true,
                  'mfa_token': 'email-mfa.jwt',
                  'email_hint': 'a***@example.com',
                })
              : null,
          () => auth.login(email: 'amrit@example.com', password: 'pw'),
        );

        expect(ok, isFalse);
        expect(auth.pendingDeviceCheck.value?.mfaTypes, [
          'phone_otp',
          'email_otp',
        ]);
        expect(auth.pendingDeviceCheck.value?.emailHint, 'a***@example.com');
      },
    );

    test('recognizes a 200 challenge response without mfa_required', () async {
      final auth = Get.put(AuthController());
      final ok = await run(
        (req) => req.url.path == '/auth/login'
            ? json({
                'mfa_token': 'email-mfa.jwt',
                'mfa_email_available': true,
                'email_hint': 'a***@example.com',
              })
            : null,
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );

      expect(ok, isFalse);
      expect(auth.pendingDeviceCheck.value?.mfaToken, 'email-mfa.jwt');
      expect(auth.pendingDeviceCheck.value?.supports('email_otp'), isTrue);
      expect(auth.isLoggedIn.value, isFalse);
    });

    test('normalizes email MFA aliases and string challenge flags', () async {
      final auth = Get.put(AuthController());
      final ok = await run(
        (req) => req.url.path == '/auth/login'
            ? json({
                'mfa_required': 'true',
                'mfa_method': 'email',
                'mfa_token': 'email-mfa.jwt',
              })
            : null,
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );

      expect(ok, isFalse);
      expect(auth.pendingDeviceCheck.value?.mfaType, 'email_otp');
      expect(auth.pendingDeviceCheck.value?.emailAvailable, isTrue);
      expect(auth.isLoggedIn.value, isFalse);
      expect(auth.token.value, isEmpty);
    });

    test(
      'redeems the email fallback at verify-device-email and continues sign-in',
      () async {
        final auth = Get.put(AuthController());
        await run(
          (req) => req.url.path == '/auth/login'
              ? json({
                  'mfa_required': true,
                  'mfa_type': 'phone_otp',
                  'mfa_token': 'email-mfa.jwt',
                  'mfa_email_available': true,
                  'mfa_email_hint': 'a***@example.com',
                })
              : null,
          () => auth.login(email: 'amrit@example.com', password: 'pw'),
        );
        expect(auth.pendingDeviceCheck.value?.emailAvailable, isTrue);
        expect(auth.pendingDeviceCheck.value?.emailHint, 'a***@example.com');

        final sent = await run(
          (req) => req.url.path == '/auth/send-device-email'
              ? json({'sent': true})
              : null,
          auth.sendDeviceEmailOtp,
        );
        expect(sent, isTrue);
        final sendBody = wire.bodyOf(
          wire.to('POST /auth/send-device-email').single,
        );
        expect(sendBody, {'mfa_token': 'email-mfa.jwt'});

        final ok = await run(
          (req) => req.url.path == '/auth/verify-device-email'
              ? json({
                  'access_token': 'access-email',
                  'refresh_token': 'refresh-email',
                  'token_type': 'bearer',
                  'needs_driver_onboarding': false,
                })
              : null,
          () => auth.completeEmailDeviceCheck('123456'),
        );

        expect(ok, isTrue);
        expect(wire.to('POST /auth/send-device-email'), hasLength(1));
        final body = wire.bodyOf(
          wire.to('POST /auth/verify-device-email').single,
        );
        expect(body['mfa_token'], 'email-mfa.jwt');
        expect(body['code'], '123456');
        expect(body.containsKey('otp'), isFalse);
        expect(body['device_id'], isNotEmpty);
        expect(body['platform'], isNotEmpty);
        expect(auth.pendingDeviceCheck.value, isNull);
        expect(auth.isLoggedIn.value, isTrue);
        expect(auth.token.value, 'access-email');
        expect(fakeKeychain[SessionSecrets.refreshToken], 'refresh-email');
        expect(wire.to('GET /users/me'), hasLength(1));
      },
    );

    test(
      'rejects an invalid email code without contacting the backend',
      () async {
        final auth = Get.put(AuthController());
        await run(
          (req) => req.url.path == '/auth/login'
              ? json({
                  'mfa_required': true,
                  'mfa_type': 'phone_otp',
                  'mfa_token': 'email-mfa.jwt',
                  'mfa_email_available': true,
                })
              : null,
          () => auth.login(email: 'amrit@example.com', password: 'pw'),
        );

        final ok = await run(
          (req) => req.url.path == '/auth/verify-device-email'
              ? json({'detail': 'should not be called'}, 400)
              : null,
          () => auth.completeEmailDeviceCheck('12345x'),
        );

        expect(ok, isFalse);
        expect(wire.to('POST /auth/verify-device-email'), isEmpty);
        expect(auth.pendingDeviceCheck.value?.mfaToken, 'email-mfa.jwt');
        expect(auth.isLoggedIn.value, isFalse);
      },
    );

    test('mfa_email_available false: the email fallback stays unavailable '
        '(old phone-only behaviour)', () async {
      final auth = Get.put(AuthController());
      await run(
        challenge, // phone-only challenge, no mfa_email_available at all
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );
      expect(auth.pendingDeviceCheck.value?.emailAvailable, isFalse);

      final ok = await run(
        (req) => null, // no request should be made
        () => auth.completeEmailDeviceCheck('123456'),
      );

      expect(ok, isFalse);
      expect(wire.to('POST /auth/verify-device-email'), isEmpty);
      expect(auth.pendingDeviceCheck.value?.mfaToken, 'mfa.jwt');
    });

    test('resend repeats the login call and replaces the mfa_token', () async {
      final auth = Get.put(AuthController());
      await run(
        (req) => req.url.path == '/auth/login'
            ? json({
                'mfa_required': true,
                'mfa_type': 'phone_otp',
                'mfa_token': 'first.jwt',
                'mfa_email_available': true,
              })
            : null,
        () => auth.login(email: 'amrit@example.com', password: 'pw'),
      );
      final firstResend = auth.pendingDeviceCheck.value?.resend;
      expect(firstResend, isNotNull);

      await run(
        (req) => req.url.path == '/auth/login'
            ? json({
                'mfa_required': true,
                'mfa_type': 'phone_otp',
                'mfa_token': 'second.jwt',
                'mfa_email_available': true,
              })
            : null,
        firstResend!,
      );

      expect(auth.pendingDeviceCheck.value?.mfaToken, 'second.jwt');
      expect(auth.pendingDeviceCheck.value?.emailAvailable, isTrue);
    });

    test(
      'a plain login no longer reads a user object from the response',
      () async {
        final auth = Get.put(AuthController());
        final ok = await run(
          (req) => req.url.path == '/auth/login'
              ? json({
                  'access_token': 'a',
                  'refresh_token': 'r',
                  'token_type': 'bearer',
                })
              : null,
          () => auth.login(email: 'amrit@example.com', password: 'pw'),
        );
        expect(ok, isTrue);
        expect(auth.userId.value, _users['id']);
        expect(auth.userFirstName.value, 'Amrit');
        expect(auth.userFullName.value, 'Amrit Singh');
      },
    );
  });

  group('no saved password: a refused refresh is the end of the session', () {
    test(
      '401 on /auth/refresh: rejected, the password is never sent',
      () async {
        SharedPreferences.setMockInitialValues({
          'is_logged_in': true,
          'auth_token': 'expired',
        });
        fakeKeychain[SessionSecrets.refreshToken] = 'dead-refresh';
        final auth = Get.put(AuthController());
        await auth.ready;

        final ok = await run(
          (req) => req.url.path == '/auth/refresh'
              ? json({'detail': 'revoked'}, 401)
              : null,
          () => auth.refreshToken(),
        );

        expect(ok, isFalse);
        expect(auth.lastRefreshRejected, isTrue);
        expect(wire.to('POST /auth/login'), isEmpty);
      },
    );

    test('a 5xx on /auth/refresh is transient, not a rejection', () async {
      SharedPreferences.setMockInitialValues({
        'is_logged_in': true,
        'auth_token': 'expired',
      });
      fakeKeychain[SessionSecrets.refreshToken] = 'refresh-1';
      final auth = Get.put(AuthController());
      await auth.ready;

      final ok = await run(
        (req) => req.url.path == '/auth/refresh'
            ? json({'detail': 'down'}, 503)
            : null,
        () => auth.refreshToken(),
      );

      expect(ok, isFalse);
      expect(auth.lastRefreshRejected, isFalse);
      expect(wire.to('POST /auth/login'), isEmpty);
    });

    test(
      'a renewed access token goes to the keychain, not SharedPreferences',
      () async {
        SharedPreferences.setMockInitialValues({'is_logged_in': true});
        fakeKeychain[SessionSecrets.accessToken] = 'expired';
        fakeKeychain[SessionSecrets.refreshToken] = 'refresh-1';
        final auth = Get.put(AuthController());
        await auth.ready;

        final ok = await run(
          (req) => req.url.path == '/auth/refresh'
              ? json({'access_token': 'access-2', 'refresh_token': 'refresh-2'})
              : null,
          () => auth.refreshToken(),
        );

        expect(ok, isTrue);
        expect(auth.token.value, 'access-2');
        expect(fakeKeychain[SessionSecrets.accessToken], 'access-2');
        expect(fakeKeychain[SessionSecrets.refreshToken], 'refresh-2');
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('auth_token'), isNull);
      },
    );
  });

  group('start-up migrations', () {
    test(
      'a password saved by an earlier build is deleted everywhere',
      () async {
        SharedPreferences.setMockInitialValues({
          'is_logged_in': true,
          // The old plain-text fallback.
          'saved_password': 'pw',
          'saved_identifier': 'amrit@example.com',
        });
        fakeKeychain[SessionSecrets.legacySavedPassword] = 'pw';
        fakeKeychain[SessionSecrets.legacySavedIdentifier] =
            'amrit@example.com';
        final auth = Get.put(AuthController());
        await auth.ready;

        expect(fakeKeychain[SessionSecrets.legacySavedPassword], isNull);
        expect(fakeKeychain[SessionSecrets.legacySavedIdentifier], isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('saved_password'), isNull);
        expect(prefs.getString('saved_identifier'), isNull);
      },
    );

    test('a plain-text access token moves to the keychain once', () async {
      SharedPreferences.setMockInitialValues({
        'is_logged_in': true,
        'auth_token': 'access-legacy',
      });
      final auth = Get.put(AuthController());
      await auth.ready;

      expect(auth.token.value, 'access-legacy');
      expect(fakeKeychain[SessionSecrets.accessToken], 'access-legacy');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('auth_token'), isNull);

      // Next start reads it from the keychain.
      Get.reset();
      final restarted = Get.put(AuthController());
      await restarted.ready;
      expect(restarted.token.value, 'access-legacy');
    });
  });

  group('needs_driver_onboarding', () {
    test('is captured from the login and survives a restart', () async {
      final auth = Get.put(AuthController());
      await run(
        (req) => req.url.path == '/auth/login'
            ? json({
                'access_token': 'a',
                'refresh_token': 'r',
                'needs_driver_onboarding': true,
              })
            : null,
        () => auth.login(email: 'rider@example.com', password: 'pw'),
      );
      expect(auth.needsDriverOnboarding.value, isTrue);

      Get.reset();
      final restarted = Get.put(AuthController());
      await restarted.ready;
      expect(restarted.needsDriverOnboarding.value, isTrue);
    });

    test(
      'a new phone sign-up can persist its profile-completion step',
      () async {
        SharedPreferences.setMockInitialValues({});
        final auth = Get.put(AuthController());
        await auth.ready;

        await auth.setNeedsDriverOnboarding(true);

        expect(auth.needsDriverOnboarding.value, isTrue);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('needs_driver_onboarding'), isTrue);
      },
    );

    test(
      'profile completion posts the selected gender with the name',
      () async {
        SharedPreferences.setMockInitialValues({
          'is_logged_in': true,
          'auth_token': 'access-1',
        });
        final auth = Get.put(AuthController());
        await auth.ready;

        final result = await run(
          (req) => req.method == 'PUT' && req.url.path == '/drivers/profile'
              ? json({'success': true})
              : null,
          () => auth.updateProfile(
            firstName: 'Junaid',
            lastName: 'Riaz',
            gender: 'Male',
          ),
        );

        expect(result.success, isTrue);
        expect(jsonDecode(wire.to('PUT /drivers/profile').single.body), {
          'first_name': 'Junaid',
          'last_name': 'Riaz',
          'gender': 'Male',
        });
      },
    );

    test(
      'phone registration persists the verified number if the session omits it',
      () async {
        SharedPreferences.setMockInitialValues({
          'is_logged_in': true,
          'auth_token': 'access-1',
        });
        final auth = Get.put(AuthController());
        await auth.ready;
        auth.pendingPhoneRegistration.value = PhoneRegistration(
          token: 'registration-token',
          finish: (_) async {
            auth.userPhone.value = '';
          },
        );

        final result = await run(
          (req) {
            if (req.url.path == '/auth/complete-phone-registration') {
              return json({
                'access_token': 'access-1',
                'refresh_token': 'refresh-1',
              });
            }
            if (req.url.path == '/users/me/phone') {
              return json({'phone': '+12045551234'});
            }
            return null;
          },
          () => auth.completePhoneRegistration(
            '+12045551234',
            'firebase-phone-id-token',
          ),
        );

        expect(result.ok, isTrue);
        expect(
          jsonDecode(
            wire.to('POST /auth/complete-phone-registration').single.body,
          ),
          {
            'phone_registration_token': 'registration-token',
            'phone': '+12045551234',
            'id_token': 'firebase-phone-id-token',
          },
        );
        expect(jsonDecode(wire.to('POST /users/me/phone').single.body), {
          'phone': '+12045551234',
          'id_token': 'firebase-phone-id-token',
        });
      },
    );

    Future<File> photo() async {
      final dir = await Directory.systemTemp.createTemp('riden_enrol_test');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/me.jpg');
      await f.writeAsBytes([0xff, 0xd8, 0xff, 0xd9]);
      return f;
    }

    test(
      'complete-driver-enrollment sends the uploaded photo and the city',
      () async {
        SharedPreferences.setMockInitialValues({
          'is_logged_in': true,
          'auth_token': 'access-1',
          'needs_driver_onboarding': true,
        });
        final auth = Get.put(AuthController());
        await auth.ready;
        final file = await photo();

        final ok = await run(
          (req) {
            if (req.url.path == '/uploads/profile-photo') {
              return json({'url': '/uploads/profile-photos/abc.jpg'});
            }
            if (req.url.path == '/auth/complete-driver-enrollment') {
              return json({
                'success': true,
                'message': 'Driver enrollment completed.',
              });
            }
            return null;
          },
          () => auth.completeDriverEnrollment(
            city: 'Winnipeg',
            marketId: 'market-wpg',
            photo: file,
          ),
        );

        expect(ok, isTrue);
        final req = wire.to('POST /auth/complete-driver-enrollment').single;
        expect(req.headers['Authorization'], 'Bearer access-1');
        expect(jsonDecode(req.body), {
          'city': 'Winnipeg',
          'market_id': 'market-wpg',
          'profile_picture': '/uploads/profile-photos/abc.jpg',
        });
        expect(auth.needsDriverOnboarding.value, isFalse);
        expect(auth.driverMarketId.value, 'market-wpg');
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('needs_driver_onboarding'), isFalse);
      },
    );

    test('409 (already completed elsewhere) clears the step too', () async {
      SharedPreferences.setMockInitialValues({
        'is_logged_in': true,
        'auth_token': 'access-1',
        'needs_driver_onboarding': true,
      });
      final auth = Get.put(AuthController());
      await auth.ready;
      final file = await photo();

      final ok = await run(
        (req) {
          if (req.url.path == '/uploads/profile-photo') {
            return json({'url': 'u'});
          }
          if (req.url.path == '/auth/complete-driver-enrollment') {
            return json({
              'detail': 'Driver enrollment is already complete.',
            }, 409);
          }
          return null;
        },
        () => auth.completeDriverEnrollment(
          city: 'Vancouver',
          marketId: 'm',
          photo: file,
        ),
      );

      expect(ok, isTrue);
      expect(auth.needsDriverOnboarding.value, isFalse);
    });

    test('a failed photo upload stops before the enrollment call', () async {
      SharedPreferences.setMockInitialValues({
        'is_logged_in': true,
        'auth_token': 'access-1',
        'needs_driver_onboarding': true,
      });
      final auth = Get.put(AuthController());
      await auth.ready;
      final file = await photo();

      final ok = await run(
        (req) => req.url.path == '/uploads/profile-photo'
            ? json({'detail': 'bad image'}, 400)
            : null,
        () => auth.completeDriverEnrollment(
          city: 'Winnipeg',
          marketId: 'm',
          photo: file,
        ),
      );

      expect(ok, isFalse);
      expect(wire.to('POST /auth/complete-driver-enrollment'), isEmpty);
      expect(auth.needsDriverOnboarding.value, isTrue);
    });
  });

  group('splitE164 (device check prefill)', () {
    test('picks the longest dial code', () {
      final r = splitE164('+923001234567')!;
      expect(r.country.dialCode, '+92');
      expect(r.local, '3001234567');
      final ca = splitE164('+1 (204) 555-0100')!;
      expect(ca.country.iso, 'CA');
      expect(ca.local, '2045550100');
    });

    test('null for a local number', () {
      expect(splitE164('2045550100'), isNull);
      expect(splitE164(''), isNull);
    });
  });
}
