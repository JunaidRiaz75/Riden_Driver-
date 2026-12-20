// Mandatory mobile-number verification (owner request 2026-12-05): every
// driver needs an SMS-verified mobile number, whatever the sign-up path.
// - E.164 validation of what the driver types;
// - `needs_phone_verification` captured from token responses and
//   GET /users/me, persisted, cleared on sign-out; missing (today's server)
//   means no gate;
// - the phone check is the FIRST landing, before enrollment / sequence /
//   Home;
// - 403 PHONE_NOT_VERIFIED from a driver call opens the check (authed_http,
//   Go Online);
// - POST /users/me/phone answers parsed (success, 401/409/422, older server).

import 'package:flutter/widgets.dart' show MediaQueryData, Size;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/auth/phone_verification.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';
import 'package:riden_driver_app/services/country_service.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/services/phone_verify_service.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';

const _canada = Country('Canada', 'CA', '+1');
const _pakistan = Country('Pakistan', 'PK', '+92');
const _uk = Country('United Kingdom', 'GB', '+44');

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
    resetDeviceState();
    Get.reset();
    DriverActivationService.I.reset();
    OnboardingService.I.reset();
    PhoneVerification.onRequired = null;
    wire = Wire();
  });
  tearDown(() {
    Get.reset();
    PhoneVerification.onRequired = null;
  });

  group('E.164', () {
    test('valid numbers', () {
      for (final v in ['+12045551234', '+923001234567', '+447911123456']) {
        expect(PhoneVerification.isValidE164(v), isTrue, reason: v);
      }
    });

    test('invalid numbers', () {
      for (final v in [
        '',
        '12045551234', // no plus
        '+02045551234', // leading zero country code
        '+1204555', // 7 digits
        '+1234567890123456', // 16 digits
        '+1 204 555 1234', // spaces
      ]) {
        expect(PhoneVerification.isValidE164(v), isFalse, reason: v);
      }
    });

    test('typed national numbers: punctuation and a trunk 0 dropped', () {
      expect(
        PhoneVerification.toE164(_canada, '(204) 555-1234'),
        '+12045551234',
      );
      expect(
        PhoneVerification.toE164(_pakistan, '0300 1234567'),
        '+923001234567',
      );
      expect(PhoneVerification.toE164(_uk, '07911 123456'), '+447911123456');
    });

    test('too short, too long or empty: null', () {
      expect(PhoneVerification.toE164(_canada, ''), isNull);
      expect(PhoneVerification.toE164(_canada, '555 12'), isNull);
      expect(PhoneVerification.toE164(_canada, '1234567890123456'), isNull);
    });
  });

  group('needs_phone_verification parsing', () {
    test('token response: missing or false means no gate', () {
      expect(PhoneVerification.needsFromAuth(null), isFalse);
      expect(PhoneVerification.needsFromAuth({'access_token': 'a'}), isFalse);
      expect(
        PhoneVerification.needsFromAuth({'needs_phone_verification': false}),
        isFalse,
      );
      expect(
        PhoneVerification.needsFromAuth({'needs_phone_verification': true}),
        isTrue,
      );
    });

    test('profile: missing leaves the stored flag alone (null)', () {
      expect(PhoneVerification.needsFromProfile({'phone': '+1'}), isNull);
      expect(
        PhoneVerification.needsFromProfile({'needs_phone_verification': true}),
        isTrue,
      );
      expect(
        PhoneVerification.needsFromProfile(
          {'id': 'u'},
          {'needs_phone_verification': false},
        ),
        isFalse,
      );
    });
  });

  group('flag captured at session start', () {
    http.Response? common(http.Request req, {Map<String, dynamic>? me}) {
      final p = req.url.path;
      if (p == '/users/me') {
        return json(me ?? {'id': 'u1', 'email': 'd@example.com'});
      }
      if (p == '/driver-rides/rating') return json({'average_rating': 0});
      return null;
    }

    Future<AuthController> login(
      Map<String, dynamic> tokens, {
      Map<String, dynamic>? me,
    }) async {
      final auth = Get.put(AuthController());
      await auth.ready;
      await withServer(
        wire,
        (req) =>
            (req.url.path == '/auth/login' ? json(tokens) : null) ??
            common(req, me: me) ??
            json({'detail': 'nope'}, 404),
        () => auth.login(email: 'd@example.com', password: 'pw'),
      );
      return auth;
    }

    test(
      'true on the token response: set, persisted, survives a restart',
      () async {
        final auth = await login({
          'access_token': 'a',
          'refresh_token': 'r',
          'needs_phone_verification': true,
          'phone_verified': false,
          'mfa_token': 'recovery-token',
        });
        expect(auth.needsPhoneVerification.value, isTrue);
        expect(auth.phoneVerificationRecoveryToken, 'recovery-token');
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('needs_phone_verification'), isTrue);

        Get.reset();
        final restarted = Get.put(AuthController());
        await restarted.ready;
        expect(restarted.needsPhoneVerification.value, isTrue);
        expect(restarted.phoneVerificationRecoveryToken, 'recovery-token');
      },
    );

    test('today\'s server (no field anywhere): no gate', () async {
      final auth = await login({'access_token': 'a', 'refresh_token': 'r'});
      expect(auth.needsPhoneVerification.value, isFalse);
    });

    test('GET /users/me can raise it for an existing account', () async {
      final auth = await login(
        {'access_token': 'a', 'refresh_token': 'r'},
        me: {
          'id': 'u1',
          'phone_verified': false,
          'needs_phone_verification': true,
        },
      );
      expect(auth.needsPhoneVerification.value, isTrue);
    });

    test('GET /users/me without the field keeps the token answer', () async {
      final auth = await login(
        {
          'access_token': 'a',
          'refresh_token': 'r',
          'needs_phone_verification': true,
        },
        me: {'id': 'u1'},
      );
      expect(auth.needsPhoneVerification.value, isTrue);
    });

    test('applyVerifiedPhone lifts it and keeps the number', () async {
      SharedPreferences.setMockInitialValues({
        'is_logged_in': true,
        'needs_phone_verification': true,
      });
      final auth = Get.put(AuthController());
      await auth.ready;
      expect(auth.needsPhoneVerification.value, isTrue);
      await auth.applyVerifiedPhone('+12045551234');
      expect(auth.needsPhoneVerification.value, isFalse);
      expect(auth.userPhone.value, '+12045551234');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('needs_phone_verification'), isFalse);
      expect(prefs.getString('user_phone'), '+12045551234');
    });
  });

  group('landing order', () {
    test('the phone check comes before everything else', () {
      expect(
        OnboardingService.landing(
          needsDriverOnboarding: true,
          needsPhoneVerification: true,
        ),
        OnboardingLanding.phoneVerification,
      );
      expect(
        OnboardingService.landing(
          needsDriverOnboarding: false,
          needsPhoneVerification: true,
        ),
        OnboardingLanding.phoneVerification,
      );
    });

    test('phone check, enrollment, and unapproved status take precedence', () {
      expect(
        OnboardingService.landing(needsDriverOnboarding: true),
        OnboardingLanding.enrollment,
      );
      expect(
        OnboardingService.landing(needsDriverOnboarding: false),
        OnboardingLanding.approvalStatus,
      );
    });

    test(
      'resolveLanding: phone check first, without asking the server',
      () async {
        final landing = await withServer(
          wire,
          (_) => json({'detail': 'nope'}, 404),
          () async {
            final auth = Get.put(AuthController());
            await auth.ready;
            auth.token.value = 'tok';
            auth.needsDriverOnboarding.value = true;
            auth.needsPhoneVerification.value = true;
            return resolveLanding(auth);
          },
        );
        expect(landing, OnboardingLanding.phoneVerification);
        expect(wire.requests, isEmpty);
      },
    );

    test(
      'resolveLanding: enrollment only once the phone is verified',
      () async {
        final auth = Get.put(AuthController());
        await auth.ready;
        auth.needsDriverOnboarding.value = true;
        auth.needsPhoneVerification.value = false;
        expect(await resolveLanding(auth), OnboardingLanding.enrollment);
      },
    );
  });

  group('403 PHONE_NOT_VERIFIED', () {
    const body =
        '{"detail":{"code":"PHONE_NOT_VERIFIED","message":"Verify your phone."}}';

    test('report: only that code opens the check', () {
      var opened = 0;
      PhoneVerification.onRequired = () => opened++;
      expect(PhoneVerification.report(403, body), isTrue);
      expect(opened, 1);
      expect(
        PhoneVerification.report(
          403,
          '{"detail":{"code":"VEHICLE_NOT_APPROVED","message":"x"}}',
        ),
        isFalse,
      );
      expect(PhoneVerification.report(403, '{"detail":"Forbidden"}'), isFalse);
      expect(PhoneVerification.report(401, body), isFalse);
      expect(PhoneVerification.report(403, 'not json'), isFalse);
      expect(opened, 1);
    });

    test('any authed driver call that gets it opens the check', () async {
      final auth = Get.put(AuthController());
      await auth.ready;
      auth.token.value = 'tok';
      var opened = 0;
      PhoneVerification.onRequired = () => opened++;
      final res = await withServer(
        wire,
        (_) => http.Response(body, 403),
        () => authedGet(Uri.parse('https://api.example/driver-rides/open')),
      );
      expect(res.statusCode, 403);
      expect(opened, 1);

      await withServer(
        wire,
        (_) => http.Response('{"detail":"Not your ride"}', 403),
        () => authedGet(Uri.parse('https://api.example/driver-rides/x')),
      );
      expect(opened, 1);
    });

    test('Go Online refusal: recognised, with the server message', () {
      final r = GoOnlineRefusal.forbidden(body);
      expect(r.code, GoOnlineRefusal.phoneNotVerified);
      expect(r.needsPhoneVerification, isTrue);
      expect(r.message, 'Verify your phone.');
      expect(r.carNotice, contains('verify your mobile number'));
      final bare = GoOnlineRefusal.forbidden(
        '{"detail":{"code":"PHONE_NOT_VERIFIED"}}',
      );
      expect(bare.message, 'Verify your mobile number to go online.');
    });

    test('openPhoneVerifyGate does nothing when signed out', () async {
      final auth = Get.put(AuthController());
      await auth.ready;
      await openPhoneVerifyGate();
      expect(auth.needsPhoneVerification.value, isFalse);
    });
  });

  group('POST /users/me/phone answer', () {
    PhoneSubmitResult parse(int status, String body) =>
        PhoneSubmitResult.fromResponse(status, body, sentPhone: '+12045551234');

    test('200: saved number', () {
      final r = parse(
        200,
        '{"success":true,"phone":"+12045551234","phone_verified":true,"message":"ok"}',
      );
      expect(r.ok, isTrue);
      expect(r.phone, '+12045551234');
      expect(r.legacyServer, isFalse);
    });

    test('409 PHONE_IN_USE / 422 PHONE_INVALID: the server message', () {
      final inUse = parse(
        409,
        '{"detail":{"code":"PHONE_IN_USE","message":"Used by another account."}}',
      );
      expect(inUse.ok, isFalse);
      expect(inUse.code, 'PHONE_IN_USE');
      expect(inUse.message, 'Used by another account.');
      final invalid = parse(
        422,
        '{"detail":{"code":"PHONE_INVALID","message":"Bad number."}}',
      );
      expect(invalid.code, 'PHONE_INVALID');
      expect(invalid.message, 'Bad number.');
    });

    test('401 string detail: shown as is', () {
      final r = parse(401, '{"detail":"Phone number does not match."}');
      expect(r.ok, isFalse);
      expect(r.message, 'Phone number does not match.');
    });

    test('older server without the route: carry on (Firebase checked it)', () {
      final r = parse(404, '{"detail":"Not Found"}');
      expect(r.ok, isTrue);
      expect(r.legacyServer, isTrue);
      expect(parse(405, '{"detail":"Method Not Allowed"}').ok, isTrue);
      // A real 404 with another meaning is an error.
      expect(parse(404, '{"detail":"User not found"}').ok, isFalse);
    });

    test(
      'submitVerifiedPhone posts phone + id_token with the session',
      () async {
        final auth = Get.put(AuthController());
        await auth.ready;
        auth.token.value = 'tok';
        final r = await withServer(
          wire,
          (_) => json({
            'success': true,
            'phone': '+12045551234',
            'phone_verified': true,
          }),
          () => submitVerifiedPhone('+12045551234', 'firebase-id-token'),
        );
        expect(r.ok, isTrue);
        final req = wire.to('POST /users/me/phone').single;
        expect(req.headers['Authorization'], 'Bearer tok');
        expect(wire.bodyOf(req), {
          'phone': '+12045551234',
          'id_token': 'firebase-id-token',
        });
      },
    );
  });
}
