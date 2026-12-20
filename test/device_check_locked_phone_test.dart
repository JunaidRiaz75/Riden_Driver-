// New-device phone check: when the challenge carries the account's number
// (`mfa_phone`), the screen shows it masked and locked — there is no field to
// type a different number — and the code goes to that number. An older server
// sends no number, so the editable field stays as the fallback.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/auth/device_check_screen.dart';
import 'package:riden_driver_app/auth/device_email_check_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

import 'support/device_harness.dart';

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  group('maskPhone', () {
    test('keeps only the country code and the last four digits', () {
      expect(maskPhone('+12045551234'), '+1 ••• ••• 1234');
      expect(maskPhone('+923001234567'), '+92 ••• ••• 4567');
      expect(maskPhone('2045551234'), '••• ••• 1234');
    });
  });

  group('DeviceCheckScreen', () {
    Future<void> pump(
      WidgetTester tester,
      DeviceCheck? check, {
      String? accountPhone,
      String? emailAddress,
      Future<bool> Function(String phone)? onPhoneVerified,
      Future<bool> Function(String code)? onEmailVerified,
      Future<bool> Function()? onEmailOtpRequested,
      void Function()? onSignedIn,
    }) async {
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed')) return;
        previous?.call(details);
      };
      addTearDown(() => FlutterError.onError = previous);
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      GoogleFonts.config.allowRuntimeFetching = false;
      resetDeviceState();
      Get.reset();
      final auth = Get.put(AuthController());
      auth.pendingDeviceCheck.value = check;
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => GetMaterialApp(
            home: Scaffold(
              body: TextButton(
                onPressed: () => Get.to(
                  () => DeviceCheckScreen(
                    accountPhone: accountPhone,
                    emailAddress: emailAddress,
                    onPhoneVerified: onPhoneVerified,
                    onEmailVerified: onEmailVerified,
                    onEmailOtpRequested:
                        onEmailOtpRequested ?? () async => true,
                    onSignedIn: onSignedIn,
                  ),
                ),
                child: const Text('previous'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('previous'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 300));
    }

    DeviceCheck check({
      String accountPhone = '',
      String masked = '',
      String emailAddress = '',
      List<String> mfaTypes = const ['phone_otp'],
      bool emailAvailable = false,
      String emailHint = '',
    }) => DeviceCheck(
      mfaToken: 'mfa.jwt',
      mfaTypes: mfaTypes,
      phoneHint: '',
      accountPhone: accountPhone,
      accountPhoneMasked: masked,
      emailHint: emailHint,
      emailAddress: emailAddress,
      emailAvailable: emailAvailable,
      finish: (_) async {},
      resend: () async {},
    );

    testWidgets('shows the account number masked with nothing to edit', (
      tester,
    ) async {
      await pump(
        tester,
        check(accountPhone: '+12045551234', masked: '+1 ••• ••• 1234'),
      );
      expect(
        find.byKey(const Key('device_check_locked_phone')),
        findsOneWidget,
      );
      expect(find.text('+1 ••• ••• 1234'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('1234', findRichText: true), findsWidgets);
      expect(
        find.textContaining('5551234'),
        findsNothing,
        reason: 'the full number is never shown',
      );
    });

    testWidgets('masks locally when the server sends no hint', (tester) async {
      await pump(tester, check(accountPhone: '+12045551234'));
      expect(find.text('+1 ••• ••• 1234'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('an older server (no number) keeps the editable field', (
      tester,
    ) async {
      await pump(
        tester,
        check(mfaTypes: const ['phone_otp', 'email_otp'], emailAvailable: true),
      );
      expect(find.byKey(const Key('device_check_locked_phone')), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      expect(
        find.byKey(const Key('device-check-try-another-way')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('device-check-try-another-way')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('device-check-email-option')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('device-check-phone-option')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('device-check-phone-option')));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('email MFA challenge returns to the normal OTP field', (
      tester,
    ) async {
      await pump(
        tester,
        check(
          emailAddress: 'driver@example.com',
          mfaTypes: const ['phone_otp', 'email_otp'],
          emailAvailable: true,
        ),
      );
      await tester.tap(find.byKey(const Key('device-check-try-another-way')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device-check-email-option')));
      await tester.pumpAndSettle();
      expect(find.text('Verify Your Email'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Account Recovery'), findsNothing);
    });

    testWidgets('email-only challenge requests a code on arrival', (
      tester,
    ) async {
      var requests = 0;
      await pump(
        tester,
        check(mfaTypes: const ['email_otp'], emailAvailable: true),
        onEmailOtpRequested: () async {
          requests++;
          return true;
        },
      );

      expect(find.text('Verify Your Email'), findsOneWidget);
      expect(find.byKey(const Key('device-check-email-code')), findsOneWidget);
      expect(requests, 1);
    });

    testWidgets('email option is hidden when the challenge says unavailable', (
      tester,
    ) async {
      await pump(
        tester,
        check(
          emailAddress: 'driver@example.com',
          mfaTypes: const ['phone_otp', 'email_otp'],
        ),
      );
      await tester.tap(find.byKey(const Key('device-check-try-another-way')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device-check-email-option')), findsNothing);
      expect(
        find.byKey(const Key('device-check-phone-option')),
        findsOneWidget,
      );
    });

    testWidgets('email option is available without an email address hint', (
      tester,
    ) async {
      await pump(
        tester,
        check(mfaTypes: const ['phone_otp', 'email_otp'], emailAvailable: true),
      );
      await tester.tap(find.byKey(const Key('device-check-try-another-way')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('device-check-email-option')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('device-check-phone-option')),
        findsOneWidget,
      );
    });

    testWidgets('email option requests a code before opening code entry', (
      tester,
    ) async {
      var requests = 0;
      await pump(
        tester,
        check(
          emailAddress: 'driver@example.com',
          mfaTypes: const ['phone_otp', 'email_otp'],
          emailAvailable: true,
        ),
        onEmailOtpRequested: () async {
          requests++;
          return true;
        },
      );
      await tester.tap(find.byKey(const Key('device-check-try-another-way')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device-check-email-option')));
      await tester.pumpAndSettle();

      expect(find.text('Verify Your Email'), findsOneWidget);
      expect(find.byKey(const Key('device-check-email-code')), findsOneWidget);
      expect(requests, 1);
    });

    testWidgets('phone selection does not request an email code', (
      tester,
    ) async {
      var requests = 0;
      await pump(
        tester,
        check(mfaTypes: const ['phone_otp', 'email_otp'], emailAvailable: true),
        onEmailOtpRequested: () async {
          requests++;
          return true;
        },
      );
      await tester.tap(find.byKey(const Key('device-check-try-another-way')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device-check-phone-option')));
      await tester.pumpAndSettle();

      expect(requests, 0);
    });

    testWidgets('locked-phone email MFA uses the normal OTP field', (
      tester,
    ) async {
      await pump(
        tester,
        check(
          accountPhone: '+12045551234',
          masked: '+1 ••• ••• 1234',
          emailAddress: 'driver@example.com',
          mfaTypes: const ['phone_otp', 'email_otp'],
          emailAvailable: true,
        ),
      );
      expect(
        find.byKey(const Key('device-check-try-another-way')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('device-check-try-another-way')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('device-check-email-option')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('device-check-email-option')));
      await tester.pumpAndSettle();
      expect(find.text('Verify Your Email'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Account Recovery'), findsNothing);
    });

    testWidgets('successful email OTP completes sign-in', (tester) async {
      var signedIn = false;
      final verified = <String>[];
      await pump(
        tester,
        check(
          accountPhone: '+12045551234',
          masked: '+1 ••• ••• 1234',
          emailAddress: 'driver@example.com',
          mfaTypes: const ['phone_otp', 'email_otp'],
          emailAvailable: true,
        ),
        onEmailVerified: (code) async {
          verified.add(code);
          return true;
        },
        onSignedIn: () => signedIn = true,
      );
      await tester.tap(find.byKey(const Key('device-check-try-another-way')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('device-check-email-option')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('device-check-email-code')),
        '123456',
      );
      await tester.tap(find.text('Verify Code'));
      await tester.pumpAndSettle();

      expect(verified, ['123456']);
      expect(signedIn, isTrue);
      expect(find.text('Account Recovery'), findsNothing);
    });

    testWidgets('phone login uses the same locked-phone screen', (
      tester,
    ) async {
      final verified = <String>[];
      await pump(
        tester,
        null,
        accountPhone: '+12045551234',
        emailAddress: 'driver@example.com',
        onPhoneVerified: (phone) async {
          verified.add(phone);
          return true;
        },
      );
      expect(
        find.byKey(const Key('device_check_locked_phone')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('device-check-try-another-way')),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      expect(verified, isEmpty);
    });

    testWidgets('device check back returns to the previous screen', (
      tester,
    ) async {
      await pump(
        tester,
        check(accountPhone: '+12045551234', masked: '+1 ••• ••• 1234'),
      );
      await tester.tap(find.byKey(const Key('device-check-back')));
      await tester.pumpAndSettle();
      expect(find.text('previous'), findsOneWidget);
      expect(find.byType(DeviceCheckScreen), findsNothing);
    });

    testWidgets('multi-method challenge defaults to locked phone', (
      tester,
    ) async {
      final challenge = check(
        accountPhone: '+12045551234',
        masked: '+1 ••• ••• 1234',
        emailAddress: 'driver@example.com',
      );
      final multiMethod = DeviceCheck(
        mfaToken: challenge.mfaToken,
        mfaTypes: const ['phone_otp', 'email_otp'],
        phoneHint: challenge.phoneHint,
        accountPhone: challenge.accountPhone,
        accountPhoneMasked: challenge.accountPhoneMasked,
        emailHint: challenge.emailHint,
        emailAddress: challenge.emailAddress,
        finish: challenge.finish,
      );
      await pump(tester, multiMethod);
      expect(
        find.byKey(const Key('device_check_locked_phone')),
        findsOneWidget,
      );
      expect(find.text('Try another way'), findsOneWidget);
      expect(find.text('Contact support'), findsOneWidget);
      expect(find.text('Verification method'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(
        find.text('Choose how you’d like to verify this device.'),
        findsNothing,
      );
    });

    testWidgets('contact support opens the account recovery form', (
      tester,
    ) async {
      await pump(
        tester,
        check(
          accountPhone: '+12045551234',
          masked: '+1 ••• ••• 1234',
          emailAddress: 'driver@example.com',
        ),
      );
      expect(
        find.byKey(const Key('device-check-contact-support')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('device-check-contact-support')));
      await tester.pumpAndSettle();
      expect(find.text('Account Recovery'), findsOneWidget);
      expect(find.byKey(const Key('account-recovery-name')), findsOneWidget);
      expect(find.byKey(const Key('account-recovery-email')), findsOneWidget);
      expect(find.byKey(const Key('account-recovery-phone')), findsOneWidget);
      expect(find.byKey(const Key('account-recovery-license')), findsOneWidget);
      expect(find.byKey(const Key('account-recovery-note')), findsOneWidget);
      await tester.tap(find.byKey(const Key('account-recovery-back')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('device-check-contact-support')),
        findsOneWidget,
      );
    });

    testWidgets('mfa_email_available false: only the old recovery link shows', (
      tester,
    ) async {
      await pump(
        tester,
        check(accountPhone: '+12045551234', emailAvailable: false),
      );
      expect(
        find.byKey(const Key('device_check_recover_account')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('device_check_verify_by_email')),
        findsNothing,
      );
    });

    testWidgets(
      'mfa_email_available true: the email-instead link replaces it, and '
      'opens DeviceEmailCheckScreen',
      (tester) async {
        var requests = 0;
        await pump(
          tester,
          check(
            accountPhone: '+12045551234',
            emailAvailable: true,
            emailHint: 'a***@example.com',
          ),
          onEmailOtpRequested: () async {
            requests++;
            return true;
          },
        );
        expect(
          find.byKey(const Key('device_check_verify_by_email')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('device_check_recover_account')),
          findsNothing,
        );

        await tester.tap(find.byKey(const Key('device_check_verify_by_email')));
        await tester.pumpAndSettle();

        expect(find.byType(DeviceEmailCheckScreen), findsOneWidget);
        expect(find.textContaining('a***@example.com'), findsOneWidget);
        expect(requests, 1);

        // Both lost: from here, the only way out is the human-reviewed
        // request form — straight there, no re-asking for an email code.
        await tester.tap(find.byKey(const Key('device_email_recover_account')));
        await tester.pumpAndSettle();

        expect(find.text('Driving Licence Number'), findsOneWidget);
        expect(find.text('Submit'), findsOneWidget);
        expect(find.text('Send Code'), findsNothing);
        expect(
          find.textContaining("Enter the email on your account"),
          findsNothing,
        );
      },
    );
  });
}
