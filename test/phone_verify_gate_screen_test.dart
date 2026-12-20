// The mandatory "Add your mobile number" screen: no back and no skip (only
// "Sign out"), prefilled from the account's phone, texts a code, checks it,
// tells the server (POST /users/me/phone) and only then continues. Firebase
// and the server call are replaced by fakes.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/auth/phone_verify_gate_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/email_recovery_service.dart';
import 'package:riden_driver_app/services/phone_verify_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';

class _FakeVerifier implements PhoneSmsVerifier {
  final sent = <String>[];
  final resends = <bool>[];
  String goodCode = '123456';
  PhoneSmsError? sendError;
  int signOuts = 0;

  @override
  Future<void> sendCode(
    String e164, {
    required void Function() onCodeSent,
    required void Function(String idToken) onAutoVerified,
    required void Function(PhoneSmsError error) onFailed,
    bool resend = false,
  }) async {
    sent.add(e164);
    resends.add(resend);
    if (sendError != null) return onFailed(sendError!);
    onCodeSent();
  }

  @override
  Future<String> confirmCode(String smsCode) async {
    if (smsCode != goodCode) {
      throw const PhoneSmsError("That code isn't right.");
    }
    return 'id-token-for-${sent.last}';
  }

  @override
  Future<void> signOut() async => signOuts++;
}

void main() {
  installFakeSecureStorage();

  late _FakeVerifier verifier;
  late List<(String, String)> submitted;
  late PhoneSubmitResult answer;
  late int verifiedCalls;
  late List<String> emailSends;
  late List<(String, String)> emailVerifies;
  late List<String> recoveryPhoneVerifies;
  late List<String> recoveryRequests;

  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  setUp(() {
    AppTypography.useGoogleFonts = false;
    // Toasts are recorded, not shown (no overlay timers left behind).
    RidenSnackbar.debugSink = (kind, title, message) =>
        throw StateError('toast suppressed in test');
    resetDeviceState();
    Get.reset();
    verifier = _FakeVerifier();
    submitted = [];
    answer = const PhoneSubmitResult(ok: true, phone: '+12045551234');
    verifiedCalls = 0;
    emailSends = [];
    emailVerifies = [];
    recoveryPhoneVerifies = [];
    recoveryRequests = [];
  });
  tearDown(() {
    AppTypography.useGoogleFonts = true;
    RidenSnackbar.debugSink = null;
    Get.reset();
  });

  Future<AuthController> signedIn({
    String phone = '',
    String email = '',
  }) async {
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'user_phone': phone,
      'user_email': email,
      'needs_phone_verification': true,
    });
    final auth = Get.put(AuthController());
    await auth.ready;
    auth.phoneVerificationRecoveryToken = 'recovery-token';
    return auth;
  }

  Future<void> pump(WidgetTester tester, {String? initialPhone}) async {
    tester.view.physicalSize = const Size(390 * 3, 1000 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => GetMaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Get.to(
                    () => PhoneVerifyGateScreen(
                      initialPhone: initialPhone,
                      verifier: verifier,
                      submit: (phone, token) async {
                        submitted.add((phone, token));
                        return answer;
                      },
                      emailSend: (email) async {
                        emailSends.add(email);
                        return const EmailRecoveryOtpResult(ok: true);
                      },
                      emailVerify: (email, code) async {
                        emailVerifies.add((email, code));
                        return const EmailRecoveryOtpResult(
                          ok: true,
                          recoveryToken: 'email-recovery-token',
                        );
                      },
                      recoveryPhoneVerify:
                          ({
                            required recoveryToken,
                            required phone,
                            required idToken,
                          }) async {
                            recoveryPhoneVerifies.add(recoveryToken);
                            return const EmailRecoveryOtpResult(
                              ok: true,
                              recoveryToken: 'updated-recovery-token',
                            );
                          },
                      recoveryRequestSubmit:
                          ({
                            required recoveryToken,
                            required name,
                            required email,
                            required phoneOnFile,
                            required licenseNumber,
                            required note,
                          }) async {
                            recoveryRequests.add(recoveryToken);
                            return const EmailRecoveryOtpResult(ok: true);
                          },
                      onVerified: () => verifiedCalls++,
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('no back or skip; an account without a phone is asked for one', (
    tester,
  ) async {
    await signedIn();
    await pump(tester);
    expect(find.text('Add your mobile number'), findsOneWidget);
    expect(find.byKey(const Key('phone-gate-number')), findsOneWidget);
    expect(find.text('Full name'), findsNothing);
    expect(find.text('Full Name'), findsNothing);
    expect(find.byKey(const Key('phone-gate-sign-out')), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    expect(find.byKey(const Key('phone-gate-contact-support')), findsNothing);
    await tester.tap(find.byKey(const Key('phone-gate-number-other-way')));
    await tester.pumpAndSettle();
    expect(find.text('Try another way'), findsOneWidget);
    expect(find.byKey(const Key('phone-gate-contact-support')), findsOneWidget);
    expect(find.text('Add a mobile number'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.textContaining('Skip'), findsNothing);
    expect(find.textContaining('Not now'), findsNothing);
    expect(PhoneVerifyGateScreen.isOpen, isTrue);

    await tester.tap(find.byKey(const Key('phone-gate-contact-support')));
    await tester.pumpAndSettle();
    expect(find.text('Account Recovery'), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-recovery-back')));
    await tester.pumpAndSettle();

    // System back is swallowed.
    final popScope = tester.widget<PopScope>(find.byType(PopScope).first);
    expect(popScope.canPop, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Try another way'), findsOneWidget);
  });

  testWidgets('registered number gets the code and is masked on screen', (
    tester,
  ) async {
    await signedIn(phone: '+923001234567');
    await pump(tester);
    expect(verifier.sent, ['+923001234567']);
    expect(find.textContaining('+92 ••• ••• 4567'), findsOneWidget);
    expect(find.textContaining('+923001234567'), findsNothing);
    expect(find.byKey(const Key('phone-gate-number')), findsNothing);
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('email placeholder does not trigger an SMS', (tester) async {
    await signedIn(phone: 'driver@example.com');
    await pump(tester);
    expect(verifier.sent, isEmpty);
    expect(find.byKey(const Key('phone-gate-number')), findsOneWidget);
    await tester.tap(find.byKey(const Key('phone-gate-number-other-way')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('phone-gate-email-option')), findsOneWidget);
  });

  testWidgets('try another way sends and verifies the registered email', (
    tester,
  ) async {
    final auth = await signedIn(
      phone: '+12045551234',
      email: 'driver@example.com',
    );
    await pump(tester);
    await tester.pump();
    await tester.tap(find.byKey(const Key('phone-gate-try-another-way')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('phone-gate-email-option')));
    await tester.pumpAndSettle();
    expect(emailSends, ['driver@example.com']);
    expect(find.text('Verify your email'), findsOneWidget);
    expect(find.textContaining('dr••••@example.com'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('email-otp-code')), '123456');
    await tester.pump();
    await tester.pump();
    expect(emailVerifies, [('driver@example.com', '123456')]);
    expect(recoveryPhoneVerifies, isEmpty);
    await tester.pumpAndSettle();
    expect(verifier.sent, ['+12045551234', '+12045551234']);
    expect(find.text('Verify your phone'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('phone-gate-code')), '123456');
    await tester.pump();
    await tester.pump();
    expect(recoveryPhoneVerifies, ['email-recovery-token']);
    expect(recoveryRequests, ['updated-recovery-token']);
    expect(verifiedCalls, 1);
    expect(auth.needsPhoneVerification.value, isFalse);
  });

  testWidgets('email OTP back returns to the verification alternatives', (
    tester,
  ) async {
    await signedIn(phone: '+12045551234', email: 'driver@example.com');
    await pump(tester);
    await tester.pump();
    await tester.tap(find.byKey(const Key('phone-gate-try-another-way')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('phone-gate-email-option')));
    await tester.pumpAndSettle();
    expect(find.text('Verify your email'), findsOneWidget);
    await tester.tap(find.byKey(const Key('email-otp-back')));
    await tester.pumpAndSettle();
    expect(find.text('Try another way'), findsOneWidget);
    expect(find.byKey(const Key('phone-gate-email-option')), findsOneWidget);
  });

  testWidgets('automatic SMS → code → server → continue', (tester) async {
    final auth = await signedIn(phone: '+12045551234');
    await pump(tester);
    await tester.pump();
    expect(verifier.sent, ['+12045551234']);
    expect(find.textContaining('+1 ••• ••• 1234'), findsOneWidget);
    expect(find.textContaining('+12045551234'), findsNothing);
    expect(find.text('Resend in 30s'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('phone-gate-code')), '123456');
    await tester.pump();
    await tester.pump();
    expect(submitted, [('+12045551234', 'id-token-for-+12045551234')]);
    expect(verifiedCalls, 1);
    expect(auth.needsPhoneVerification.value, isFalse);
    expect(auth.userPhone.value, '+12045551234');
    expect(verifier.signOuts, greaterThan(0));
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('wrong code: message, nothing sent to the server', (
    tester,
  ) async {
    final auth = await signedIn(phone: '+12045551234');
    await pump(tester);
    await tester.pump();
    await tester.enterText(find.byKey(const Key('phone-gate-code')), '000000');
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('phone-gate-error')), findsOneWidget);
    expect(find.text("That code isn't right."), findsOneWidget);
    expect(submitted, isEmpty);
    expect(verifiedCalls, 0);
    expect(auth.needsPhoneVerification.value, isTrue);
    await tester.pump(const Duration(seconds: 31));
  });

  Future<void> typeNumber(WidgetTester tester, String digits) async {
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('phone-gate-number')),
        matching: find.byType(TextField),
      ),
      digits,
    );
    await tester.tap(find.byKey(const Key('phone-gate-send')));
    await tester.pump();
  }

  testWidgets('missing registered number: type one, verify it', (tester) async {
    final auth = await signedIn();
    await pump(tester);
    expect(verifier.sent, isEmpty);
    String? sentNotice;
    RidenSnackbar.debugSink = (kind, title, message) {
      if (title == 'Code sent') sentNotice = message;
      throw StateError('toast suppressed in test');
    };
    await typeNumber(tester, '2045559876');
    expect(verifier.sent, ['+12045559876']);
    expect(find.textContaining('+1 ••• ••• 9876'), findsOneWidget);
    expect(find.textContaining('+12045559876'), findsNothing);
    expect(sentNotice, contains('+1 ••• ••• 9876'));
    expect(sentNotice, isNot(contains('+12045559876')));
    answer = const PhoneSubmitResult(ok: true, phone: '+12045559876');
    await tester.enterText(find.byKey(const Key('phone-gate-code')), '123456');
    await tester.pump();
    await tester.pump();
    expect(submitted, [('+12045559876', 'id-token-for-+12045559876')]);
    expect(verifiedCalls, 1);
    expect(auth.userPhone.value, '+12045559876');
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('invalid typed number: message, no SMS', (tester) async {
    await signedIn();
    await pump(tester);
    await typeNumber(tester, '12');
    expect(verifier.sent, isEmpty);
    expect(
      find.text('Enter a valid mobile number, including the area code.'),
      findsWidgets,
    );
  });

  testWidgets(
    'registered number wrong: try another way → use a different number',
    (tester) async {
      await signedIn(phone: '+12045551234');
      await pump(tester);
      await tester.pump();
      await tester.tap(find.byKey(const Key('phone-gate-try-another-way')));
      await tester.pumpAndSettle();
      expect(find.text('Use a different number'), findsOneWidget);
      await tester.tap(find.byKey(const Key('phone-gate-new-number-option')));
      await tester.pumpAndSettle();
      await typeNumber(tester, '2045559876');
      expect(verifier.sent, ['+12045551234', '+12045559876']);
      await tester.enterText(
        find.byKey(const Key('phone-gate-code')),
        '123456',
      );
      await tester.pump();
      await tester.pump();
      expect(submitted.single.$1, '+12045559876');
      await tester.pump(const Duration(seconds: 31));
    },
  );

  testWidgets('number in use: server message, then enter another number', (
    tester,
  ) async {
    final auth = await signedIn(phone: '+12045551234');
    answer = const PhoneSubmitResult(
      ok: false,
      code: 'PHONE_IN_USE',
      message: 'This number is used by another account.',
    );
    await pump(tester);
    await tester.pump();
    await tester.enterText(find.byKey(const Key('phone-gate-code')), '123456');
    await tester.pump();
    await tester.pump();
    expect(
      find.text('This number is used by another account.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('phone-gate-number')), findsOneWidget);
    expect(verifiedCalls, 0);
    expect(auth.needsPhoneVerification.value, isTrue);
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('resend waits for the cooldown, then reuses the number', (
    tester,
  ) async {
    await signedIn(phone: '+12045551234');
    await pump(tester);
    await tester.pump();
    await tester.tap(find.byKey(const Key('phone-gate-resend')));
    await tester.pump();
    expect(verifier.sent.length, 1);
    await tester.pump(const Duration(seconds: 31));
    expect(find.text('Resend'), findsOneWidget);
    await tester.tap(find.byKey(const Key('phone-gate-resend')));
    await tester.pump();
    expect(verifier.sent, ['+12045551234', '+12045551234']);
    expect(verifier.resends, [false, true]);
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('SMS send failure (too many requests): shown', (tester) async {
    await signedIn(phone: '+12045551234');
    verifier.sendError = const PhoneSmsError(
      'Too many attempts. Please wait a few minutes and try again.',
      code: 'too-many-requests',
    );
    await pump(tester);
    await tester.pump();
    expect(
      find.text('Too many attempts. Please wait a few minutes and try again.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('phone-gate-resend')), findsOneWidget);
  });
}
