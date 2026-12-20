// Hypothesis: when the documents checklist could not be loaded (empty list)
// but the server's activation status says the documents step needs the
// driver, RegistrationSteps.resumeKey returns null. ComplianceScreen._continue
// treats null as "every driver step is done" and opens the Approval status,
// whose Upload/Continue action brings the driver straight back to _continue
// -> null -> Approval status again (ping-pong, documents never reachable).
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_sequence.dart';
import 'package:riden_driver_app/features/onboarding/registration_steps.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';

Map<String, dynamic> s(String k, String st) =>
    {'key': k, 'label': k, 'done': st == 'done', 'state': st};

void main() {
  test('resumeKey is null only when no driver step is left', () {
    final status = DriverActivationStatus.parse({
      'verification_status': 'pending',
      'can_go_online': false,
      'next_step': 'documents',
      'steps': [
        s('market', 'done'),
        s('profile_photo', 'done'),
        s('license', 'pending'),
        s('documents', 'action_needed'),
        s('vehicle', 'action_needed'),
        s('record_check_certificate', 'pending'),
      ],
    })!;
    final p = OnboardingSequence.resolve(activation: status, termsAccepted: true);
    expect(p.current, OnboardingStep.documents);
    expect(p.driverStepsLeft, isTrue);
    // Checklist request failed -> ComplianceScreen._items is empty.
    final key = RegistrationSteps.resumeKey(p, const [], DateTime.now());
    expect(key, isNotNull,
        reason: 'null makes _continue() open the approval status although a driver step is left');
  });
}
