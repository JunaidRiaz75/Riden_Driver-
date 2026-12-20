// Sign-in asks the server how the typed email's account signs in: one with
// no password hides the password form and points at the right button,
// instead of letting a login attempt fail with a confusing "Invalid
// credentials". HTTP is the scripted zone client from
// support/device_harness.dart.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/auth/sign_in_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

import 'support/device_harness.dart';

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  group('AuthController.loginMethods', () {
    late Wire wire;

    setUp(() {
      resetDeviceState();
      Get.reset();
      wire = Wire();
    });

    test('reads the methods list and sends the email as a query param',
        () async {
      final auth = Get.put(AuthController());
      final methods = await withServer(
          wire,
          (_) => json({
                'methods': ['google', 'phone_otp']
              }),
          () => auth.loginMethods('ada@example.com'));
      expect(methods, {'google', 'phone_otp'});
      final req = wire.to('GET /auth/login-methods').single;
      expect(req.url.queryParameters['email'], 'ada@example.com');
    });

    test('no account: empty methods, still status 200', () async {
      final auth = Get.put(AuthController());
      final methods = await withServer(
          wire, (_) => json({'email': 'x@example.com', 'methods': []}),
          () => auth.loginMethods('x@example.com'));
      expect(methods, isEmpty);
    });

    test('a network failure returns empty, never throws', () async {
      final auth = Get.put(AuthController());
      final methods = await withServer(
          wire,
          (_) => throw Exception('offline'),
          () => auth.loginMethods('ada@example.com'));
      expect(methods, isEmpty);
    });

    test('a non-200 response returns empty', () async {
      final auth = Get.put(AuthController());
      final methods = await withServer(
          wire,
          (_) => json({'detail': 'nope'}, 500),
          () => auth.loginMethods('ada@example.com'));
      expect(methods, isEmpty);
    });
  });

  group('SignInScreen passwordless detection', () {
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
      Get.put(AuthController());
      wire = Wire();
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => const GetMaterialApp(home: SignInScreen()),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('a password account keeps the normal form', (tester) async {
      await withServer(
          wire,
          (_) => json({
                'methods': ['password', 'google']
              }),
          () async {
        await pump(tester);
        await tester.enterText(
            find.byType(TextField).first, 'ada@example.com');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('Password'), findsOneWidget);
        expect(find.text('Sign In'), findsOneWidget);
        expect(
            find.byKey(const Key('sign-in-passwordless-note')), findsNothing);
      });
    });

    testWidgets(
        'a Google/Apple-only account hides the password form and rings both',
        (tester) async {
      await withServer(
          wire,
          (_) => json({
                'methods': ['google', 'apple']
              }),
          () async {
        await pump(tester);
        await tester.enterText(
            find.byType(TextField).first, 'ada@example.com');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(
            find.byKey(const Key('sign-in-passwordless-note')),
            findsOneWidget);
        expect(find.text('Password'), findsNothing);
        expect(find.text('Forgot Password?'), findsNothing);
        expect(find.text('Sign In'), findsNothing);
        expect(find.byKey(const Key('sign-in-highlight-google')),
            findsOneWidget);
        expect(find.byKey(const Key('sign-in-highlight-apple')),
            findsOneWidget);
        expect(find.byKey(const Key('sign-in-highlight-phone_otp')),
            findsNothing);
      });
    });

    testWidgets('a phone-only account rings the phone button',
        (tester) async {
      await withServer(
          wire,
          (_) => json({
                'methods': ['phone_otp']
              }),
          () async {
        await pump(tester);
        await tester.enterText(
            find.byType(TextField).first, 'ada@example.com');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('Password'), findsNothing);
        expect(find.byKey(const Key('sign-in-highlight-phone_otp')),
            findsOneWidget);
        expect(find.byKey(const Key('sign-in-highlight-google')),
            findsNothing);
      });
    });

    testWidgets('no account for the email keeps the normal form',
        (tester) async {
      await withServer(wire, (_) => json({'methods': []}), () async {
        await pump(tester);
        await tester.enterText(
            find.byType(TextField).first, 'nobody@example.com');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('Password'), findsOneWidget);
        expect(find.text('Sign In'), findsOneWidget);
      });
    });

    testWidgets('a failed lookup keeps the normal form, never blocks sign-in',
        (tester) async {
      await withServer(wire, (_) => throw Exception('offline'), () async {
        await pump(tester);
        await tester.enterText(
            find.byType(TextField).first, 'ada@example.com');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('Password'), findsOneWidget);
        expect(find.text('Sign In'), findsOneWidget);
      });
    });

    testWidgets('only a complete email is looked up, once typing pauses',
        (tester) async {
      await withServer(
          wire,
          (_) => json({
                'methods': ['google']
              }),
          () async {
        await pump(tester);
        for (final text in ['ada', 'ada@example', '+12045551234']) {
          await tester.enterText(find.byType(TextField).first, text);
          await tester.pump(const Duration(seconds: 1));
        }
        expect(wire.to('GET /auth/login-methods'), isEmpty);

        await tester.enterText(
            find.byType(TextField).first, 'ada@example.co');
        await tester.pump(const Duration(milliseconds: 200));
        await tester.enterText(
            find.byType(TextField).first, 'ada@example.com');
        await tester.pump(const Duration(seconds: 1));
        expect(wire.to('GET /auth/login-methods'), hasLength(1));
      });
    });

    testWidgets('a late answer about an edited email is ignored',
        (tester) async {
      await withServer(wire, (req) {
        final email = req.url.queryParameters['email'];
        return json({
          'methods': email == 'ada@example.com' ? ['google'] : ['password']
        });
      }, () async {
        await pump(tester);
        await tester.enterText(
            find.byType(TextField).first, 'ada@example.com');
        // Edited again before the 600ms debounce for the first value fires:
        // only the second lookup should ever land, and its answer
        // ('password' -> normal form) is what the screen should show.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.enterText(find.byType(TextField).first, 'b@example.com');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('Password'), findsOneWidget);
        expect(
            find.byKey(const Key('sign-in-passwordless-note')), findsNothing);
      });
    });
  });
}
