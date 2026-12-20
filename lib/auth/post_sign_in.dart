import 'package:get/get.dart';
import 'package:riden_driver_app/Registration/activation_status_screen.dart';
import 'package:riden_driver_app/Registration/compliance_screen.dart';
import 'package:riden_driver_app/auth/confirm_name_screen.dart';
import 'package:riden_driver_app/auth/device_check_screen.dart';
import 'package:riden_driver_app/auth/driver_enrollment_screen.dart';
import 'package:riden_driver_app/auth/phone_verify_gate_screen.dart';
import 'package:riden_driver_app/services/phone_verify_service.dart';
import 'package:riden_driver_app/auth/sign_up_prefill.dart';
import 'package:riden_driver_app/auth/sign_up_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/home/home.dart';

/// True when neither Apple, Google, nor any other sign-in path left a usable
/// name on the profile — an empty first/last name, or the 'Driver'
/// placeholder [AuthController] falls back to when nothing was known at all
/// (signInWithApple / signInWithGoogle). [ConfirmNameScreen] asks for it.
bool nameIncomplete(AuthController auth) {
  final first = auth.userFirstName.value.trim();
  final last = auth.userLastName.value.trim();
  return first.isEmpty || first == 'Driver' || last.isEmpty;
}

/// Where every sign-in path lands once a session exists, from the one
/// onboarding order ([OnboardingService]):
///  * the mandatory mobile-number SMS check when the server said
///    `needs_phone_verification` (Google / Apple accounts with no number,
///    unverified numbers) — before anything else;
///  * the one-time city + photo step when the token response said
///    `needs_driver_onboarding`, or a new phone sign-up set it locally;
///  * the onboarding sequence, at its first unfinished step, for a driver
///    who still has steps to do (it used to be Home, so a half-registered
///    driver had to find the way back through the banner);
///  * Approval Status when onboarding is complete but the driver is not
///    activated (including while under review or when status is unavailable);
///  * Home only once the server confirms activation.
Future<void> goAfterSignIn() async {
  final auth = Get.find<AuthController>();
  final landing = await resolveLanding(auth);
  // DriverEnrollmentScreen asks for the name itself (combined with the city
  // step) — ConfirmNameScreen would only ask the same thing twice.
  if (landing != OnboardingLanding.enrollment && nameIncomplete(auth)) {
    await Get.to(() => const ConfirmNameScreen());
  }
  switch (landing) {
    case OnboardingLanding.phoneVerification:
      Get.to(
        () => DeviceCheckScreen(
          accountPhone: auth.userPhone.value,
          emailAddress: auth.userEmail.value,
          recoveryToken: auth.phoneVerificationRecoveryToken,
          onPhoneVerified: _completePostSignInPhoneVerification,
          onSignedIn: goAfterSignIn,
        ),
      );
    case OnboardingLanding.enrollment:
      Get.offAll(() => const DriverEnrollmentScreen());
    case OnboardingLanding.sequence:
      Get.offAll(() => const ComplianceScreen());
    case OnboardingLanding.approvalStatus:
      openApprovalStatusGate();
    case OnboardingLanding.home:
      Get.offAll(() => const HomeScreen());
  }
}

/// Keeps an unactivated driver on Approval Status across sign-in and launch.
void openApprovalStatusGate() {
  Get.offAll(
    () => ActivationStatusScreen(
      lockUntilActivated: true,
      onAction: (action) {
        if (action == ActivationAction.done ||
            action == ActivationAction.goOnline) {
          Get.offAll(() => const HomeScreen());
        }
      },
    ),
  );
}

Future<bool> _completePostSignInPhoneVerification(String phone) async {
  final auth = Get.find<AuthController>();
  final idToken = await auth.currentFirebaseIdToken();
  if (idToken == null || idToken.isEmpty) return false;
  final result = await submitVerifiedPhone(phone, idToken);
  if (!result.ok) return false;
  await auth.applyVerifiedPhone(result.phone ?? phone);
  return true;
}

/// Reads the activation + terms status (bounded) and decides the landing.
Future<OnboardingLanding> resolveLanding(
  AuthController auth, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  if (auth.needsPhoneVerification.value) {
    return OnboardingLanding.phoneVerification;
  }
  if (auth.needsDriverOnboarding.value) return OnboardingLanding.enrollment;
  final progress = await OnboardingService.I.refresh(timeout: timeout);
  return OnboardingService.landing(
    needsDriverOnboarding: auth.needsDriverOnboarding.value,
    progress: progress,
  );
}

/// The server refused a driver call with 403 PHONE_NOT_VERIFIED (or Go Online
/// did): remember it and open the verify screen in place of the whole stack
/// (it has no way back; only "Sign out"). Nothing when signed out or when the
/// screen is already up.
Future<void> openPhoneVerifyGate() async {
  if (!Get.isRegistered<AuthController>()) return;
  final auth = Get.find<AuthController>();
  if (!auth.isLoggedIn.value) return;
  await auth.setNeedsPhoneVerification(true);
  // Several driver calls can be refused at once: open it once.
  final now = DateTime.now();
  final last = _phoneGateOpenedAt;
  if (PhoneVerifyGateScreen.isOpen ||
      (last != null && now.difference(last) < const Duration(seconds: 2))) {
    return;
  }
  _phoneGateOpenedAt = now;
  Get.offAll(
    () => DeviceCheckScreen(
      accountPhone: auth.userPhone.value,
      emailAddress: auth.userEmail.value,
      recoveryToken: auth.phoneVerificationRecoveryToken,
      onPhoneVerified: _completePostSignInPhoneVerification,
      onSignedIn: goAfterSignIn,
    ),
  );
}

DateTime? _phoneGateOpenedAt;

/// After a sign-in call that returned no session: if the backend asked for
/// the phone step-up instead, open it. Returns true when it did.
bool openDeviceCheckIfPending({String? phone, void Function()? onSignedIn}) {
  final auth = Get.find<AuthController>();
  // A Google / Apple account with no mobile number: verify one first; the
  // server issues the session for it (POST /auth/complete-phone-registration).
  if (auth.pendingPhoneRegistration.value != null) {
    Get.to(
      () => PhoneVerifyGateScreen(
        initialPhone: '',
        submit: auth.completePhoneRegistration,
        onVerified: onSignedIn,
      ),
    );
    return true;
  }
  final check = auth.pendingDeviceCheck.value;
  if (check == null) return false;
  Get.to(
    () => DeviceCheckScreen(
      phone: phone,
      accountPhone: check.accountPhone,
      emailAddress: check.emailAddress,
      onSignedIn: onSignedIn,
    ),
  );
  return true;
}

/// After a sign-in call that returned no session: if no account exists for
/// what was typed ([AuthController.noAccountFor]), open sign-up with it filled
/// in instead of showing an error. Returns true when it did.
///
/// [prefill] overrides the parsed value (the phone screen knows the exact
/// country). [replace] swaps the current screen for sign-up (phone sign-in),
/// so Back returns to the sign-in form; otherwise sign-up is pushed on top of
/// it and Back finds the form exactly as it was.
bool openSignUpIfNoAccount({SignUpPrefill? prefill, bool replace = false}) {
  final auth = Get.find<AuthController>();
  final typed = auth.noAccountFor.value;
  if (typed == null) return false;
  auth.noAccountFor.value = null;
  final value = prefill ?? SignUpPrefill.fromIdentifier(typed);
  if (replace) {
    Get.off(() => SignupScreen(prefill: value));
  } else {
    Get.to(() => SignupScreen(prefill: value));
  }
  return true;
}
