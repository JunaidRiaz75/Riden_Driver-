import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_sequence.dart';
import 'package:riden_driver_app/features/onboarding/registration_steps.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';

Map<String, dynamic> _status(
  Map<String, String> states, {
  String verification = 'under_review',
}) {
  final s = {
    'market': 'done',
    'profile_photo': 'action_needed',
    'license': 'pending',
    'documents': 'action_needed',
    'vehicle': 'action_needed',
    'record_check_certificate': 'pending',
    ...states,
  };
  return {
    'verification_status': verification,
    'can_go_online': false,
    'steps': [
      for (final e in s.entries)
        {
          'key': e.key,
          'label': e.key,
          'done': e.value == 'done',
          'state': e.value,
        },
    ],
    'next_step': s.entries
        .where((e) => e.value == 'action_needed')
        .map((e) => e.key)
        .firstOrNull,
    'message': 'm',
  };
}

OnboardingProgress _resolve(
  Map<String, String> states, {
  bool? terms = true,
  bool needsDriverOnboarding = false,
  String verification = 'under_review',
  bool hasProfilePhoto = false,
}) => OnboardingSequence.resolve(
  activation: DriverActivationStatus.parse(
    _status(states, verification: verification),
  )!,
  termsAccepted: terms,
  needsDriverOnboarding: needsDriverOnboarding,
  hasProfilePhoto: hasProfilePhoto,
);

OnboardingItem _doc(String key, {bool uploaded = false}) =>
    OnboardingItem.fromRow({
      'key': key,
      'label': key,
      'uploaded': uploaded,
      'status': uploaded ? 'pending' : null,
    });

void main() {
  final now = DateTime(2026, 11, 29, 12);

  test('legal acceptance comes before the required profile photo', () {
    final beforeTerms = _resolve({}, terms: false);
    expect(beforeTerms.current, OnboardingStep.terms);
    expect(beforeTerms.canOpen(OnboardingStep.profilePhoto), isFalse);
    expect(
      RegistrationSteps.resumeKey(beforeTerms, const [], now),
      RegistrationSteps.legalKey,
    );

    final afterTerms = _resolve({});
    expect(afterTerms.current, OnboardingStep.profilePhoto);
    expect(afterTerms.view(OnboardingStep.terms).isFinished, isTrue);
    expect(afterTerms.canOpen(OnboardingStep.terms), isTrue);
    expect(afterTerms.canOpen(OnboardingStep.documents), isFalse);
    expect(
      RegistrationSteps.resumeKey(afterTerms, const [], now),
      RegistrationSteps.profilePhotoKey,
    );
  });

  test('the missing photo blocks documents and the vehicle', () {
    final progress = _resolve({});
    final docs = [_doc('insurance')];

    expect(progress.current, OnboardingStep.profilePhoto);
    expect(progress.canOpen(OnboardingStep.documents), isFalse);
    expect(RegistrationSteps.lockedKeys(progress, docs), {
      'insurance',
      RegistrationSteps.addCarKey,
    });
    expect(
      RegistrationSteps.resumeKey(progress, docs, now),
      RegistrationSteps.profilePhotoKey,
    );
    expect(
      RegistrationSteps.completed(
        progress,
        docs,
        now,
      )[RegistrationSteps.profilePhotoKey],
      isFalse,
    );
  });

  test('an uploaded photo satisfies a stale action-needed activation row', () {
    final progress = _resolve(
      {'profile_photo': 'action_needed'},
      hasProfilePhoto: true,
    );

    expect(progress.view(OnboardingStep.profilePhoto).isFinished, isTrue);
    expect(progress.current, OnboardingStep.documents);
  });

  test('adding the photo unblocks documents and then Review', () {
    final documents = _resolve({'profile_photo': 'done'});
    expect(documents.current, OnboardingStep.documents);
    expect(documents.canOpen(OnboardingStep.documents), isTrue);
    expect(
      RegistrationSteps.resumeKey(documents, [_doc('insurance')], now),
      'insurance',
    );

    final review = _resolve({
      'profile_photo': 'done',
      'documents': 'pending',
      'vehicle': 'pending',
    });
    expect(review.current, OnboardingStep.review);
    expect(review.driverStepsLeft, isFalse);
  });

  test('a missing city still comes first (and an auto-enrolled account)', () {
    var progress = _resolve({'market': 'action_needed'});
    expect(progress.current, OnboardingStep.city);
    expect(progress.canOpen(OnboardingStep.terms), isFalse);
    expect(
      progress.view(OnboardingStep.profilePhoto).status,
      OnboardingStepStatus.locked,
    );

    progress = _resolve({'market': 'done'}, needsDriverOnboarding: true);
    expect(progress.current, OnboardingStep.city);
  });

  test('an activated driver is never held by the photo', () {
    final progress = _resolve({
      'documents': 'done',
      'vehicle': 'done',
    }, verification: 'verified');
    expect(progress.activated, isTrue);
    expect(
      progress.view(OnboardingStep.profilePhoto).status,
      OnboardingStepStatus.done,
    );
  });
}
