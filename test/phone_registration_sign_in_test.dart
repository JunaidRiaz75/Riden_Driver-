// Google / Apple sign-in for an account with no mobile number: the server
// answers `phone_registration_required` (no session) and issues the session
// only at POST /auth/complete-phone-registration once a number is verified.
// Before this the app read that 200 as a failed sign-in ("Could not sign in
// with Google") and signed the driver out.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

void main() {
  final controller =
      File('lib/controllers/auth_controller.dart').readAsStringSync();
  final postSignIn = File('lib/auth/post_sign_in.dart').readAsStringSync();
  final signUp = File('lib/auth/sign_up_screen.dart').readAsStringSync();

  test('Google and Apple sign-in say this build finishes phone registration',
      () {
    expect(
      "'phone_registration_supported': true".allMatches(controller).length,
      2,
    );
  });

  test('the answer is handled before the access-token check, both providers',
      () {
    expect(
      RegExp(r"if \(_beginPhoneRegistration\(data, finish: finish\)\) "
              r"return null;\s+final access = data\['access_token'\];")
          .allMatches(controller)
          .length,
      2,
    );
  });

  test('the sign-in screens open the phone screen for it, redeemed by '
      'completePhoneRegistration', () {
    final i = postSignIn.indexOf('bool openDeviceCheckIfPending(');
    expect(i, greaterThan(-1));
    final body = postSignIn.substring(i, i + 900);
    expect(body, contains('pendingPhoneRegistration.value != null'));
    expect(body, contains('submit: auth.completePhoneRegistration'));
    expect(body.indexOf('pendingPhoneRegistration'),
        lessThan(body.indexOf('pendingDeviceCheck')));
  });

  test('the endpoint and the pending state', () {
    expect(ApiConstants.completePhoneRegistrationEndpoint,
        endsWith('/auth/complete-phone-registration'));
    final pending = PhoneRegistration(token: 't', finish: (_) async {});
    expect(pending.token, 't');
  });

  test('a verified new phone sign-up continues through profile completion', () {
    expect(
      signUp,
      contains('await authController.setNeedsDriverOnboarding(true)'),
    );
    expect(signUp, contains('onVerified: () =>'));
    expect(signUp, contains('const DriverEnrollmentScreen()'));
  });
}
