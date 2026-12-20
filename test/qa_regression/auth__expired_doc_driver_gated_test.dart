// Hypothesis: a driver who WAS activated and whose licence later expired is
// moved by the backend's expiry sweep (document_expiry_service._restrict)
// from verified -> under_review with doc_expiry_restricted_at set. The app's
// OnboardingProgress.gates doc says such a driver is "never held back", but
// resolve() keys `activated` only on verification_status/can_go_online, so
// the driver is gated: landing = sequence, Menu > Vehicles locked.
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_sequence.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';

Map<String, dynamic> s(String k, String st) =>
    {'key': k, 'label': k, 'done': st == 'done', 'state': st};

void main() {
  test('expired-document (restricted) driver is not held back by onboarding', () {
    // Shape of GET /drivers/me/activation-status after the expiry sweep.
    final status = DriverActivationStatus.parse({
      'verification_status': 'under_review',
      'onboarding_completed_at': '2026-09-01T10:00:00Z',
      'can_go_online': false,
      'next_step': 'documents',
      'steps': [
        s('market', 'done'),
        s('profile_photo', 'done'),
        s('license', 'done'),
        s('documents', 'action_needed'), // licence expired
        s('vehicle', 'done'),
        s('record_check_certificate', 'done'),
      ],
    })!;
    final p = OnboardingSequence.resolve(activation: status, termsAccepted: true);
    expect(p.gates, isFalse, reason: 'gates doc: activated driver with a later-expired document is never held back');
    expect(p.canOpen(OnboardingStep.vehicle), isTrue, reason: 'Menu > Vehicles should open');
    expect(
      OnboardingService.landing(needsDriverOnboarding: false, progress: p),
      OnboardingLanding.home,
    );
  });
}
