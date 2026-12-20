import 'package:flutter/foundation.dart';

import 'package:riden_driver_app/models/driver_activation_status.dart';

/// The driver onboarding steps, in the one order every screen uses.
///
/// City, profile photo, documents and vehicle follow the backend's
/// activation order (`STEP_KEYS` in `app/services/driver_activation.py`:
/// market → profile_photo → license → documents → vehicle →
/// record_check_certificate). The backend's `license` and
/// `record_check_certificate` steps are Riden's work (always `pending` for
/// the driver), so they fold into [review]. The terms are not an activation
/// step on the server (they live in `/users/me/terms-status`); they come
/// before the profile photo and documents so the driver agrees first.
///
/// Not steps: bank details (`blocking: false`, never holds a driver back),
/// the post-activation photo check, email verification (a go-online policy,
/// not activation).
enum OnboardingStep {
  city,
  terms,
  profilePhoto,
  documents,
  vehicle,
  review;

  /// The backend activation step behind this one, when there is one.
  String? get serverKey => switch (this) {
    OnboardingStep.city => 'market',
    OnboardingStep.profilePhoto => 'profile_photo',
    OnboardingStep.documents => 'documents',
    OnboardingStep.vehicle => 'vehicle',
    _ => null,
  };

  String get title => switch (this) {
    OnboardingStep.city => 'City',
    OnboardingStep.profilePhoto => 'Profile photo',
    OnboardingStep.terms => 'Legal Agreements',
    OnboardingStep.documents => 'Documents',
    OnboardingStep.vehicle => 'Vehicle',
    OnboardingStep.review => 'Review',
  };
}

/// Where one step stands.
enum OnboardingStepStatus {
  /// The driver's part is done and nothing is waiting on Riden.
  done,

  /// The driver's part is done; Riden is reviewing it.
  inReview,

  /// The first step that needs the driver: where the flow resumes.
  current,

  /// After [current]: can't be opened until the earlier steps are done.
  locked,
}

@immutable
class OnboardingStepView {
  const OnboardingStepView(this.step, this.status, {this.detail});

  final OnboardingStep step;
  final OnboardingStepStatus status;

  /// The server's line for the step, when it sent one.
  final String? detail;

  bool get isFinished =>
      status == OnboardingStepStatus.done ||
      status == OnboardingStepStatus.inReview;
}

/// The resolved sequence: which step the driver is on, what can be opened.
@immutable
class OnboardingProgress {
  const OnboardingProgress._({
    required this.steps,
    required this.currentIndex,
    required this.activated,
    required this.rejected,
    required this.fromServer,
    required this.documentResubmissionNeeded,
    int? reachIndex,
  }) : reachIndex = reachIndex ?? currentIndex;

  /// Every step, in order.
  final List<OnboardingStepView> steps;

  /// Index of the first step the driver still has to do; the [review] step
  /// once every driver step is done.
  final int currentIndex;

  /// The admin activated the driver: onboarding is over, nothing gated.
  final bool activated;

  /// The application was rejected: nothing to resume, nothing gated.
  final bool rejected;

  /// Built from a real server answer (not a stand-in for an older server
  /// or a missing answer).
  final bool fromServer;

  /// At least one rejected or admin-requested driver/vehicle document needs
  /// a replacement upload, after onboarding was already submitted.
  final bool documentResubmissionNeeded;

  /// How far the driver may open steps: the first step that still needs
  /// action.
  final int reachIndex;

  OnboardingStep get current => steps[currentIndex].step;
  int get total => steps.length;

  /// 1-based, for "Step N of M".
  int get stepNumber => currentIndex + 1;
  String get progressLabel => 'Step $stepNumber of $total';

  /// True while the driver still has something to do before the review.
  bool get driverStepsLeft =>
      !activated && !rejected && current != OnboardingStep.review;

  /// Whether entry points must route through the sequence: only for a
  /// driver the server says is still onboarding. An activated driver (even
  /// with a document that later expired) and a rejected one are never
  /// held back by it.
  bool get gates => fromServer && !activated && !rejected;

  OnboardingStepView view(OnboardingStep s) =>
      steps.firstWhere((v) => v.step == s);

  /// The driver may open [s]: a finished step (to look at it again) or the
  /// current one — never a step after the first unfinished one.
  bool canOpen(OnboardingStep s) {
    if (!gates) return true;
    final i = OnboardingStep.values.indexOf(s);
    return i <= reachIndex;
  }
}

/// Turns the backend's activation status into the one ordered sequence.
class OnboardingSequence {
  const OnboardingSequence._();

  /// [activation] is `GET /drivers/me/activation-status` (null: no answer).
  ///
  /// [termsAccepted]: true / false from `/users/me/terms-status`; null means
  /// unknown and keeps the legal-agreement step unfinished.
  ///
  /// [needsDriverOnboarding]: an auto-enrolled account with no city yet
  /// (the token response's `needs_driver_onboarding`; the server no longer
  /// sets it for a missing photo alone).
  ///
  /// A missing profile photo is required before documents and vehicle.
  ///
  /// [documentsUploaded] / [hasVehicle] stand in only where the server sent
  /// no such step (an older server).
  static OnboardingProgress resolve({
    DriverActivationStatus? activation,
    bool? termsAccepted,
    bool needsDriverOnboarding = false,
    bool? documentsUploaded,
    bool hasVehicle = false,
    bool hasProfilePhoto = false,
    bool documentResubmissionNeeded = false,
  }) {
    final rejected = activation?.isRejected ?? false;
    // Activated now, or once was: the server stamps onboarding_completed_at
    // at activation and keeps it, so a driver whose document later expired
    // (back to under_review) is not sent through onboarding again.
    final activated =
        activation != null &&
        (activation.canGoOnline ||
            activation.verificationStatus == 'verified' ||
            (activation.onboardingCompletedAt != null && !rejected));

    ActivationStep? row(String? key) {
      if (key == null || activation == null) return null;
      for (final s in activation.steps) {
        if (s.key == key) return s;
      }
      return null;
    }

    /// done / inReview / null (the driver still has to act).
    OnboardingStepStatus? statusOf(OnboardingStep step) {
      if (activated) return OnboardingStepStatus.done;
      final r = row(step.serverKey);
      switch (step) {
        case OnboardingStep.city:
          if (needsDriverOnboarding) return null;
          if (r == null) return OnboardingStepStatus.done;
          return r.needsDriver ? null : OnboardingStepStatus.done;
        case OnboardingStep.profilePhoto:
          if (needsDriverOnboarding) return null;
          if (hasProfilePhoto) return OnboardingStepStatus.done;
          if (r != null) {
            return r.needsDriver ? null : OnboardingStepStatus.done;
          }
          return null;
        case OnboardingStep.terms:
          return termsAccepted == true ? OnboardingStepStatus.done : null;
        case OnboardingStep.documents:
          if (r == null) {
            return documentsUploaded == false
                ? null
                : OnboardingStepStatus.done;
          }
          if (r.needsDriver) return null;
          return r.state == ActivationStep.stateDone
              ? OnboardingStepStatus.done
              : OnboardingStepStatus.inReview;
        case OnboardingStep.vehicle:
          if (r == null) return hasVehicle ? OnboardingStepStatus.done : null;
          if (r.needsDriver) return null;
          return r.state == ActivationStep.stateDone
              ? OnboardingStepStatus.done
              : OnboardingStepStatus.inReview;
        case OnboardingStep.review:
          // Riden's turn: the review is never "done" until activation.
          return null;
      }
    }

    final finished = [for (final s in OnboardingStep.values) statusOf(s)];
    final last = OnboardingStep.values.length - 1;
    var reach = -1;
    for (var i = 0; i < finished.length; i++) {
      if (finished[i] == null) {
        reach = i;
        break;
      }
    }
    if (reach < 0 || rejected) reach = last;
    final current = reach;

    final steps = <OnboardingStepView>[
      for (var i = 0; i < OnboardingStep.values.length; i++)
        OnboardingStepView(
          OnboardingStep.values[i],
          i < current
              ? (finished[i] ?? OnboardingStepStatus.done)
              : i == current
              ? (activated
                    ? OnboardingStepStatus.done
                    : OnboardingStepStatus.current)
              : (finished[i] != null && !rejected
                    // Done out of order earlier (e.g. a document rejected
                    // after the vehicle went in): still viewable.
                    ? finished[i]!
                    : OnboardingStepStatus.locked),
          detail: row(OnboardingStep.values[i].serverKey)?.detail,
        ),
    ];
    return OnboardingProgress._(
      steps: steps,
      currentIndex: current,
      activated: activated,
      rejected: rejected,
      fromServer: activation?.fromServer ?? false,
      documentResubmissionNeeded: documentResubmissionNeeded,
      reachIndex: reach,
    );
  }
}
