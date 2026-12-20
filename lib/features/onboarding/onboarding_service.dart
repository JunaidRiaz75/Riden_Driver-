import 'dart:async';

import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_sequence.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/services/missing_document_finder.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/services/terms_service.dart';

/// Where a signed-in driver lands.
enum OnboardingLanding {
  /// The mandatory SMS check of the account's mobile number
  /// (`needs_phone_verification`); before every other step.
  phoneVerification,

  /// The one-time city + photo step (auto-enrolled account).
  enrollment,

  /// The onboarding sequence, at the first unfinished step.
  sequence,

  /// Approval status (not activated, rejected, or no answer from the server).
  approvalStatus,

  /// Home (activated).
  home,
}

/// The single source of truth for "which onboarding step is the driver on":
/// the backend activation status ([DriverActivationService]) plus the terms
/// status, resolved by [OnboardingSequence]. Every entry point (sign-in,
/// splash, Home's banner, Menu, Go Online, pushes) asks this.
class OnboardingService {
  OnboardingService._();
  static final OnboardingService I = OnboardingService._();

  static const legalAcceptedPreferenceKey = 'legal_agreements_accepted';
  static const _explicitAcceptanceRequiredKey =
      'legal_agreements_explicit_acceptance_required';

  /// Terms accepted (or not required) for the driver's market; null until
  /// the server answered.
  final terms = Rxn<bool>();

  void reset() => terms.value = null;

  /// Accepted / not required, declined / required, or unknown.
  static bool? termsDone(Map<String, dynamic>? status) {
    if (status == null) return null;
    if (status['is_compliant'] == true ||
        status['requires_terms_acceptance'] == false) {
      return true;
    }
    if (status['is_compliant'] == false ||
        status['requires_terms_acceptance'] == true) {
      return false;
    }
    return null;
  }

  /// New accounts must explicitly accept terms in the app, even if a server
  /// response reports them as compliant by default.
  Future<void> requireExplicitTermsAcceptance() async {
    terms.value = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(legalAcceptedPreferenceKey, false);
    await prefs.setBool(_explicitAcceptanceRequiredKey, true);
  }

  /// Records the explicit action from the Legal Terms sheet.
  Future<void> recordTermsAccepted() async {
    terms.value = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(legalAcceptedPreferenceKey, true);
    await prefs.setBool(_explicitAcceptanceRequiredKey, false);
  }

  /// Re-reads the terms status. Keeps the last answer when offline.
  Future<bool?> refreshTerms() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_explicitAcceptanceRequiredKey) == true &&
        prefs.getBool(legalAcceptedPreferenceKey) != true) {
      terms.value = false;
      return false;
    }
    final done = termsDone(await TermsService.getStatus());
    if (done != null) terms.value = done;
    return terms.value;
  }

  AuthController? get _auth =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;

  /// The sequence from what is known now.
  OnboardingProgress progress({
    DriverActivationStatus? activation,
    bool? termsAccepted,
    bool? documentsUploaded,
    bool hasProfilePhoto = false,
    bool documentResubmissionNeeded = false,
  }) {
    final auth = _auth;
    return OnboardingSequence.resolve(
      activation: activation ?? DriverActivationService.I.status.value,
      termsAccepted: termsAccepted ?? terms.value,
      needsDriverOnboarding: auth?.needsDriverOnboarding.value ?? false,
      documentsUploaded: documentsUploaded,
      hasVehicle:
          (auth?.hasVehicle.value ?? false) ||
          (auth?.vehicleId.value.isNotEmpty ?? false),
      hasProfilePhoto:
          hasProfilePhoto ||
          (auth?.userAvatar.value.trim().isNotEmpty ?? false),
      documentResubmissionNeeded: documentResubmissionNeeded,
    );
  }

  /// Re-reads activation and terms together (bounded by [timeout]) and
  /// resolves. Null when the activation status couldn't be read at all.
  Future<OnboardingProgress?> refresh({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      await Future.wait([
        DriverActivationService.I.refresh(),
        refreshTerms(),
      ]).timeout(timeout);
    } catch (_) {
      // Timeout / offline: resolve from whatever is cached.
    }
    final activation = DriverActivationService.I.status.value;
    if (activation == null) return null;
    var current = progress(activation: activation);
    final needsDocumentCheck =
        current.gates &&
        (current.current == OnboardingStep.documents ||
            current.current == OnboardingStep.vehicle);
    if (needsDocumentCheck) {
      List<Map<String, dynamic>>? actionable;
      try {
        actionable = await MissingDocumentFinder.actionableDocuments().timeout(
          const Duration(seconds: 5),
        );
      } catch (_) {
        actionable = null;
      }
      final statusSignalsReview =
          activation.onboardingStatus ==
              DriverActivationStatus.onboardingUnderReview &&
          (activation.documentsStep?.needsDriver == true ||
              activation.vehicleStep?.needsDriver == true);
      current = progress(
        activation: activation,
        documentResubmissionNeeded:
            actionable?.isNotEmpty == true || statusSignalsReview,
      );
    }
    return current;
  }

  /// Where to land after sign-in or on launch. An unknown or unactivated
  /// account stays on Approval Status; Home is reserved for activated
  /// drivers. The phone check and enrollment step come first.
  static OnboardingLanding landing({
    required bool needsDriverOnboarding,
    OnboardingProgress? progress,
    bool needsPhoneVerification = false,
  }) {
    if (needsPhoneVerification) return OnboardingLanding.phoneVerification;
    if (needsDriverOnboarding) return OnboardingLanding.enrollment;
    if (progress?.documentResubmissionNeeded == true) {
      return OnboardingLanding.approvalStatus;
    }
    if (progress != null && opensSequence(progress)) {
      return OnboardingLanding.sequence;
    }
    if (progress?.activated == true) return OnboardingLanding.home;
    return OnboardingLanding.approvalStatus;
  }

  /// Whether an entry point that isn't tied to one step opens the sequence:
  /// the server says the driver is onboarding and a driver step is left.
  static bool opensSequence(OnboardingProgress progress) =>
      progress.gates && progress.driverStepsLeft;
}
