// Part 4/5 of the location/market/province audit: Apple/Google sign-in name
// confirmation + profile name validation. `nameIncomplete()` is the gate
// `goAfterSignIn()` checks before its existing enrollment/sequence/home
// landing; `ConfirmNameScreen` is what it shows while the gate is open.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/auth/confirm_name_screen.dart';
import 'package:riden_driver_app/auth/device_check_screen.dart';
import 'package:riden_driver_app/auth/driver_enrollment_screen.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';

import 'support/device_harness.dart';

/// A fully-activated activation-status body — lands on Home (see
/// "activated: Home" in onboarding_sequence_test.dart), so these tests can
/// isolate the name-confirmation gate from the enrollment-skips-it case,
/// which is covered separately below.
Map<String, dynamic> _activatedStatus() => {
  'verification_status': 'verified',
  'can_go_online': true,
  'steps': [
    {'key': 'market', 'label': 'market', 'done': true, 'state': 'done'},
    {'key': 'documents', 'label': 'documents', 'done': true, 'state': 'done'},
    {'key': 'vehicle', 'label': 'vehicle', 'done': true, 'state': 'done'},
  ],
  'next_step': null,
  'message': 'm',
};

const _terms = {
  'is_compliant': true,
  'requires_terms_acceptance': true,
  'market_id': 'm1',
  'role': 'driver',
};

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  group('nameIncomplete', () {
    late AuthController auth;

    setUp(() {
      resetDeviceState();
      Get.reset();
      auth = Get.put(AuthController());
    });
    tearDown(() => Get.reset());

    test('an empty first or last name is incomplete', () {
      auth.userFirstName.value = '';
      auth.userLastName.value = 'Khan';
      expect(nameIncomplete(auth), isTrue);

      auth.userFirstName.value = 'Roomi';
      auth.userLastName.value = '   ';
      expect(nameIncomplete(auth), isTrue);
    });

    test('the "Driver" no-name placeholder is incomplete', () {
      auth.userFirstName.value = 'Driver';
      auth.userLastName.value = 'whoever';
      expect(nameIncomplete(auth), isTrue);
    });

    test('a real first and last name is complete', () {
      auth.userFirstName.value = 'Roomi';
      auth.userLastName.value = 'Khan';
      expect(nameIncomplete(auth), isFalse);
    });
  });

  group('goAfterSignIn: name confirmation gate', () {
    late Wire wire;

    setUp(() {
      AppTypography.useGoogleFonts = false;
      resetDeviceState();
      Get.reset();
      DriverActivationService.I.reset();
      OnboardingService.I.reset();
      wire = Wire();
    });
    tearDown(() {
      AppTypography.useGoogleFonts = true;
      Get.reset();
      DriverActivationService.I.reset();
      OnboardingService.I.reset();
    });

    Widget app(Widget home) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, child) =>
          GetMaterialApp(theme: ThemeData.dark(), home: home),
    );

    Future<AuthController> signedIn() async {
      final auth = Get.put(AuthController());
      await auth.ready;
      auth.token.value = 'tok';
      auth.driverMarketId.value = 'm1';
      return auth;
    }

    Widget goButton() => Builder(
      builder: (ctx) => Scaffold(
        body: TextButton(onPressed: goAfterSignIn, child: const Text('go')),
      ),
    );

    FutureOr<http.Response> Function(http.Request) activatedServer() => (req) {
      if (req.url.path.endsWith('/drivers/me/activation-status')) {
        return json(_activatedStatus());
      }
      if (req.url.path.endsWith('/users/me/terms-status')) {
        return json(_terms);
      }
      return json({'detail': 'not found'}, 404);
    };

    testWidgets('an incomplete name shows Confirm Your Name before landing', (
      tester,
    ) async {
      final auth = await signedIn();
      auth.userFirstName.value = 'Driver';
      auth.userLastName.value = '';

      await tester.pumpWidget(app(goButton()));
      await withServer(wire, activatedServer(), () async {
        await tester.tap(find.text('go'));
        // Settles safely: ConfirmNameScreen's own push transition finishes
        // and nothing beyond it runs (goAfterSignIn stays suspended on the
        // pushed route, which nothing in this test pops).
        await tester.pumpAndSettle();
      });

      expect(find.byType(ConfirmNameScreen), findsOneWidget);
      expect(find.text('Confirm Your Name'), findsOneWidget);
    });

    testWidgets(
      'a complete name skips Confirm Your Name and goes straight to landing',
      (tester) async {
        final auth = await signedIn();
        auth.userFirstName.value = 'Roomi';
        auth.userLastName.value = 'Khan';

        await tester.pumpWidget(app(goButton()));
        // Not pumpAndSettle(): landing on Home here is expected to throw —
        // HomeScreen needs a full app's worth of controllers this test
        // doesn't register, which is no part of what this test checks. A few
        // bounded pumps are enough to carry goAfterSignIn's name check and
        // the scripted server's landing resolution through to the
        // navigation call; the resulting (expected, unrelated) build error
        // is swallowed below instead of failing the test.
        await withServer(wire, activatedServer(), () async {
          await tester.tap(find.text('go'));
          for (var i = 0; i < 5; i++) {
            await tester.pump();
          }
        });
        tester.takeException();

        expect(find.byType(ConfirmNameScreen), findsNothing);
      },
    );

    testWidgets(
      'enrollment landing skips Confirm Your Name even with an incomplete '
      'name — DriverEnrollmentScreen asks for it itself',
      (tester) async {
        final auth = await signedIn();
        auth.needsDriverOnboarding.value = true; // enrollment, no network
        auth.userFirstName.value = 'Driver';
        auth.userLastName.value = '';
        auth.userGender.value = 'Female';

        await tester.pumpWidget(app(goButton()));
        await tester.tap(find.text('go'));
        // Not pumpAndSettle(): the landing screen here (DriverEnrollmentScreen)
        // fires its own real network call in initState, which this test has
        // no fake server for. A few bounded pumps are enough to carry
        // goAfterSignIn's synchronous checks and its no-network
        // (needsDriverOnboarding) landing resolution through to the
        // navigation call, without waiting on that unrelated network call.
        for (var i = 0; i < 5; i++) {
          await tester.pump();
        }

        expect(find.byType(ConfirmNameScreen), findsNothing);
        expect(find.byType(DriverEnrollmentScreen), findsOneWidget);
        expect(find.byKey(const Key('enrollment-gender')), findsOneWidget);
        final gender = tester.widget<CustomDropdownField>(
          find.byKey(const Key('enrollment-gender')),
        );
        expect(gender.value, 'Female');
        expect(
          gender.items.map((item) => item.value),
          ['Male', 'Female', 'Other'],
        );
      },
    );

    testWidgets(
      'phone verification uses the shared locked-phone verification screen',
      (tester) async {
        final auth = await signedIn();
        auth.needsPhoneVerification.value = true;
        auth.userPhone.value = '+12045551234';
        auth.userEmail.value = 'driver@example.com';
        auth.userFirstName.value = 'Roomi';
        auth.userLastName.value = 'Khan';

        await tester.pumpWidget(app(goButton()));
        await tester.tap(find.text('go'));
        await tester.pumpAndSettle();

        expect(find.byType(DeviceCheckScreen), findsOneWidget);
        expect(
          find.byKey(const Key('device_check_locked_phone')),
          findsOneWidget,
        );
        expect(find.text('Try another way'), findsOneWidget);
        await tester.tap(find.byKey(const Key('device-check-back')));
        await tester.pumpAndSettle();
        expect(find.text('go'), findsOneWidget);
      },
    );
  });
}
