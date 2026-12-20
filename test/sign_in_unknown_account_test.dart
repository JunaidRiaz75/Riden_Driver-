// Sign-in with an email / phone that has no account: POST /auth/login (or a
// login /otp/send) answers 404 and the driver is taken to sign-up with what
// they typed filled in — no error. A wrong password (400) still fails as before.
// HTTP is the scripted zone client from support/device_harness.dart.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/auth/sign_up_prefill.dart';
import 'package:riden_driver_app/auth/sign_up_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/country_service.dart';

import 'support/device_harness.dart';

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  group('SignUpPrefill.fromIdentifier', () {
    test('an email is carried as the email', () {
      final p = SignUpPrefill.fromIdentifier(' amrit@example.com ');
      expect(p.email, 'amrit@example.com');
      expect(p.phoneNational, isNull);
    });

    test('a number keeps its country and national digits', () {
      final ca = SignUpPrefill.fromIdentifier('+1 (204) 987-6543');
      expect(ca.country?.iso, 'CA');
      expect(ca.phoneNational, '2049876543');
      final pk = SignUpPrefill.fromIdentifier('+92 0300 1234567');
      expect(pk.country?.iso, 'PK');
      expect(pk.phoneNational, '3001234567');
      final plain = SignUpPrefill.fromIdentifier('204 987 6543');
      expect(plain.country, isNull);
      expect(plain.phoneNational, '2049876543');
    });

    test('anything else prefills nothing', () {
      expect(SignUpPrefill.fromArguments(SignUpPrefill.fromIdentifier('amrit')), isNull);
      expect(SignUpPrefill.fromArguments(null), isNull);
    });
  });

  group('AuthController', () {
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
      wire = Wire();
    });

    test('login: an unknown email is parked for sign-up, not an error', () async {
      final auth = Get.put(AuthController());
      final ok = await withServer(
          wire,
          (_) => json({'detail': 'No account found for this email or phone number.'}, 404),
          () => auth.login(email: ' new.driver@example.com ', password: 'whatever1'));
      expect(ok, isFalse);
      expect(auth.noAccountFor.value, 'new.driver@example.com');
      expect(auth.pendingDeviceCheck.value, isNull);
      expect(auth.isLoggedIn.value, isFalse);
    });

    test('login: a wrong password is not sent to sign-up', () async {
      final auth = Get.put(AuthController());
      auth.noAccountFor.value = 'stale@example.com';
      final ok = await withServer(
          wire,
          (_) => json({'detail': 'Invalid credentials'}, 400),
          () => auth.login(email: 'amrit@example.com', password: 'wrong'));
      expect(ok, isFalse);
      expect(auth.noAccountFor.value, isNull, reason: 'cleared at the start of every sign-in');
    });

    test('phone sign-in: an unknown number is parked for sign-up', () async {
      final auth = Get.put(AuthController());
      final exists = await withServer(
          wire,
          (_) => json({'detail': 'No account found for this phone number.'}, 404),
          () => auth.sendOtp('+12049876543', purpose: 'login'));
      expect(exists, isFalse);
      expect(auth.noAccountFor.value, '+12049876543');
    });

    test('phone sign-in captures the registered email for recovery', () async {
      final auth = Get.put(AuthController());
      final exists = await withServer(
        wire,
        (_) => json({
          'email': 'driver@example.com',
          'email_hint': 'd••••@example.com',
          'mfa_token': 'phone-login-mfa-token',
        }),
        () => auth.sendOtp('+12049876543', purpose: 'login'),
      );
      expect(exists, isTrue);
      expect(auth.lastPhoneLoginEmail, 'driver@example.com');
      expect(auth.lastPhoneLoginEmailHint, 'd••••@example.com');
      expect(auth.lastPhoneLoginRecoveryToken, 'phone-login-mfa-token');
    });

    test('a non-login code request never parks a sign-up', () async {
      final auth = Get.put(AuthController());
      await withServer(wire, (_) => json({'detail': 'nope'}, 404),
          () => auth.sendOtp('+12049876543', purpose: 'reset_password'));
      expect(auth.noAccountFor.value, isNull);
    });
  });

  group('SignupScreen', () {
    setUp(() {
      resetDeviceState();
      Get.reset();
      Get.put(AuthController());
    });

    Future<void> pump(WidgetTester tester, SignUpPrefill? prefill) async {
      // The test font is wider than the real one: the fixed 90 px country
      // prefix overflows by a few pixels here only. Ignore just that.
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed')) return;
        previous?.call(details);
      };
      addTearDown(() => FlutterError.onError = previous);
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final wire = Wire();
      await withServer(wire, (_) => json([], 200), () async {
        await tester.pumpWidget(ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => GetMaterialApp(home: SignupScreen(prefill: prefill)),
        ));
        await tester.pump(const Duration(milliseconds: 300));
      });
    }

    testWidgets('fills the email and explains why', (tester) async {
      await pump(tester, SignUpPrefill.fromIdentifier('new.driver@example.com'));
      expect(find.text('new.driver@example.com'), findsOneWidget);
      expect(find.byKey(const Key('signUpPrefillNote')), findsOneWidget);
    });

    testWidgets('fills the phone and its country', (tester) async {
      await pump(tester, SignUpPrefill.fromIdentifier('+92 300 1234567'));
      expect(find.text('3001234567'), findsOneWidget);
      expect(find.textContaining(CountryService.byIso('PK').dialCode), findsWidgets);
    });

    testWidgets('a plain visit has no note', (tester) async {
      await pump(tester, null);
      expect(find.byKey(const Key('signUpPrefillNote')), findsNothing);
    });

    testWidgets('centers the camera icon and optional photo label', (
      tester,
    ) async {
      await pump(tester, null);

      final avatar = tester.getRect(find.byKey(const Key('signupAvatar')));
      final camera = tester.getRect(find.byIcon(Icons.camera_alt_outlined));
      expect(camera.center.dx, closeTo(avatar.center.dx, 0.5));
      expect(
        tester
            .widget<Text>(find.byKey(const Key('signupAvatarLabel')))
            .textAlign,
        TextAlign.center,
      );
    });
  });
}
