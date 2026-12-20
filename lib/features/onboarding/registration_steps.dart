import 'package:riden_driver_app/features/onboarding/onboarding_sequence.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';

/// Maps the Registration sheet's rows onto the onboarding sequence: which
/// rows are locked, which are finished, and which row "Continue" resumes.
/// Pure, so the gating is testable without the map-backed screen.
class RegistrationSteps {
  const RegistrationSteps._();

  static const cityKey = 'city';
  static const profilePhotoKey = 'profile_photo';
  static const legalKey = 'legal_agreements';
  static const addCarKey = 'add_car';
  static const driverAbstractKey = 'driver_abstract';

  /// Stand-in for "the documents step" while the checklist has no rows.
  static const documentsStepKey = 'documents_step';

  /// The step a row belongs to; any other key is a document.
  static OnboardingStep stepOf(String key) => switch (key) {
    cityKey => OnboardingStep.city,
    profilePhotoKey => OnboardingStep.profilePhoto,
    legalKey => OnboardingStep.terms,
    addCarKey => OnboardingStep.vehicle,
    _ => OnboardingStep.documents,
  };

  /// Every onboarding key used to compute row state, in progression order.
  static List<String> orderedKeys(Iterable<OnboardingItem> documents) => [
    cityKey,
    legalKey,
    profilePhotoKey,
    for (final d in documents) d.key,
    addCarKey,
  ];

  /// A document the driver still has to send (nothing, or a rejected /
  /// expired / re-requested one). Never one Riden marked as not needed for
  /// this driver (exempt), whatever its status.
  static bool documentNeedsUpload(OnboardingItem d, DateTime now) {
    if (d.exempt) return false;
    final s = d.state(now);
    return s == DocState.notUploaded || s == DocState.needsNewUpload;
  }

  static bool _isIcbcDriverRecord(OnboardingItem document) {
    final identity = '${document.key} ${document.label}'.toLowerCase();
    return document.key == driverAbstractKey ||
        (identity.contains('icbc') &&
            (identity.contains('record') || identity.contains('abstract')));
  }

  /// All the market's documents are sent (null before the checklist loads).
  static bool? documentsUploaded(
    List<OnboardingItem>? documents,
    DateTime now,
  ) {
    if (documents == null) return null;
    return !documents.any((d) => documentNeedsUpload(d, now));
  }

  /// Rows the driver can't open yet: everything past the current step.
  static Set<String> lockedKeys(
    OnboardingProgress progress,
    Iterable<OnboardingItem> documents,
  ) => {
    for (final k in orderedKeys(documents))
      if (!progress.canOpen(stepOf(k))) k,
  };

  /// Uploaded documents stay read-only until the server asks for a new copy.
  static Set<String> uploadLockedKeys(
    Iterable<OnboardingItem> documents,
    DateTime now,
  ) => {
    for (final d in documents)
      if (!d.exempt &&
          d.uploaded &&
          (!d.canUpload(now) ||
              (_isIcbcDriverRecord(d) && !documentNeedsUpload(d, now))))
        d.key,
  };

  /// The ✓ "Submitted" marks: the step's own state for the fixed rows, the
  /// document's own state for each document.
  static Map<String, bool> completed(
    OnboardingProgress progress,
    Iterable<OnboardingItem> documents,
    DateTime now,
  ) => {
    cityKey: progress.view(OnboardingStep.city).isFinished,
    profilePhotoKey: progress.view(OnboardingStep.profilePhoto).isFinished,
    legalKey: progress.view(OnboardingStep.terms).isFinished,
    for (final d in documents) d.key: !documentNeedsUpload(d, now),
    addCarKey: progress.view(OnboardingStep.vehicle).isFinished,
  };

  /// The row "Continue" opens: the first unfinished thing in the current
  /// step (for documents, the first one still to send). Null once every
  /// driver step is done (Continue then opens the approval status).
  static String? resumeKey(
    OnboardingProgress progress,
    List<OnboardingItem> documents,
    DateTime now,
  ) {
    if (!progress.driverStepsLeft) return null;
    return switch (progress.current) {
      OnboardingStep.city => cityKey,
      OnboardingStep.profilePhoto => profilePhotoKey,
      OnboardingStep.terms => legalKey,
      OnboardingStep.documents =>
        documents
                .where((d) => documentNeedsUpload(d, now))
                .map((d) => d.key)
                .firstOrNull ??
            // Never an exempt document while another one is listed.
            documents.where((d) => !d.exempt).map((d) => d.key).firstOrNull ??
            documents.map((d) => d.key).firstOrNull ??
            // Checklist not loaded: still point at the documents step.
            documentsStepKey,
      OnboardingStep.vehicle => addCarKey,
      OnboardingStep.review => null,
    };
  }

  /// "Step N of M · Step name" for the sheet.
  static String progressLabel(OnboardingProgress progress) =>
      '${progress.progressLabel} · ${progress.current.title}';
}
