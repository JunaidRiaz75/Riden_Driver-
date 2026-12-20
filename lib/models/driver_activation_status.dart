/// One row of the activation checklist (GET /drivers/me/activation-status).
class ActivationStep {
  const ActivationStep({
    required this.key,
    required this.label,
    required this.done,
    required this.state,
    this.detail,
    this.blocking = true,
    this.reason,
    this.vehicleId,
  });

  final String key;
  final String label;
  final bool done;

  /// False for an informational step that never holds the driver back (the
  /// `bank_details` step: needed before the first payout, not to go online).
  /// Older payloads have no `blocking`: every step blocks.
  final bool blocking;

  /// The vehicle step's why (API Item 9): `none` (add a vehicle),
  /// `documents` (upload [vehicleId]'s paperwork), `rejected`, `review`.
  final String? reason;

  /// The vehicle the vehicle step is about, when there is one.
  final String? vehicleId;

  static const bankDetailsKey = 'bank_details';
  static const vehicleReasonDocuments = 'documents';
  static const vehicleReasonRejected = 'rejected';

  /// done | pending (Riden acts next) | action_needed (the driver does).
  /// Older payloads without `state` fall back to done / pending.
  final String state;
  final String? detail;

  static const stateDone = 'done';
  static const statePending = 'pending';
  static const stateActionNeeded = 'action_needed';

  bool get needsDriver => state == stateActionNeeded;

  /// ✅ done, ⏳ waiting on Riden, ❌ the driver has to act, ℹ️ something
  /// to do that doesn't hold them back (a non-blocking step).
  String get emoji => switch (state) {
    stateDone => '✅',
    stateActionNeeded => blocking ? '❌' : 'ℹ️',
    _ => '⏳',
  };

  static ActivationStep? parse(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key']?.toString() ?? '';
    if (key.isEmpty) return null;
    final done = raw['done'] == true;
    final state = raw['state']?.toString();
    final detail = raw['detail']?.toString().trim();
    final reason = raw['reason']?.toString().trim();
    final vehicleId = raw['vehicle_id']?.toString().trim();
    return ActivationStep(
      key: key,
      label: raw['label']?.toString() ?? key,
      done: done,
      state: (state == null || state.isEmpty)
          ? (done ? stateDone : statePending)
          : state,
      detail: (detail == null || detail.isEmpty) ? null : detail,
      // Strictly `false`: a missing or odd value keeps the step blocking.
      blocking: raw['blocking'] != false,
      reason: (reason == null || reason.isEmpty) ? null : reason,
      vehicleId: (vehicleId == null || vehicleId.isEmpty) ? null : vehicleId,
    );
  }
}

/// Whether this driver is activated (may go online), and what is left.
///
/// The ONLY source of "approved" in the app. `/users/me.is_verified` is an
/// account-level flag registration sets to true, so it says nothing about
/// activation (K0-1: every new driver used to see "You Are Approved").
class DriverActivationStatus {
  const DriverActivationStatus({
    required this.canGoOnline,
    required this.message,
    this.verificationStatus,
    this.steps = const [],
    this.nextStep,
    this.rejectionReason,
    this.fromServer = true,
    this.onboardingStatus,
    this.onboardingStep,
    this.onboardingStartedAt,
    this.onboardingCompletedAt,
    this.firstRideCompletedAt,
    this.photoCheck,
  });

  // ── Phase K Item 4 (additive; null from an older server) ──

  /// incomplete | under_review | approved | active | rejected.
  final String? onboardingStatus;

  /// The activation step the driver is at (in progress only).
  final String? onboardingStep;
  final DateTime? onboardingStartedAt;
  final DateTime? onboardingCompletedAt;
  final DateTime? firstRideCompletedAt;

  /// Item 3 photo lock: selfie_required | pending_review | expired |
  /// suspended, or null (no lock; a `photo_check` step is then absent too).
  final String? photoCheck;

  static const onboardingIncomplete = 'incomplete';
  static const onboardingUnderReview = 'under_review';
  static const onboardingApproved = 'approved';
  static const onboardingActive = 'active';
  static const onboardingRejected = 'rejected';

  /// The onboarding status, derived for an older server that doesn't send it.
  String get effectiveOnboardingStatus {
    final s = onboardingStatus;
    if (s != null && s.isNotEmpty) return s;
    if (isRejected) return onboardingRejected;
    if (canGoOnline) return onboardingApproved;
    return steps.any((x) => x.needsDriver && x.blocking)
        ? onboardingIncomplete
        : onboardingUnderReview;
  }

  /// One calm line for where the driver is.
  String get onboardingHeadline {
    if (photoCheck != null) {
      return switch (photoCheck) {
        'pending_review' => 'Your photo check is being reviewed',
        'suspended' => 'Going online is paused',
        _ => 'A quick photo check is needed',
      };
    }
    return switch (effectiveOnboardingStatus) {
      onboardingIncomplete => 'A few things left to finish',
      onboardingUnderReview => "You're all set — we're reviewing",
      onboardingApproved => "You're approved — ready for your first trip",
      onboardingActive => "You're fully set up",
      onboardingRejected => 'Application not approved',
      _ => 'Setting up your account',
    };
  }

  /// pending | under_review | verified | rejected, or null (no profile yet).
  final String? verificationStatus;

  /// True only once an admin activated the driver.
  final bool canGoOnline;
  final List<ActivationStep> steps;

  /// The step key to act on next, or null.
  final String? nextStep;
  final String? rejectionReason;
  final String message;

  /// False for the stand-in used when the server has no such endpoint.
  final bool fromServer;

  bool get isRejected => verificationStatus == 'rejected';

  /// The `bank_details` step, when the server sends one.
  ActivationStep? get bankDetailsStep {
    for (final s in steps) {
      if (s.key == ActivationStep.bankDetailsKey) return s;
    }
    return null;
  }

  /// Bank details still to add (never blocks going online).
  bool get bankDetailsNeeded => bankDetailsStep?.needsDriver == true;

  /// The vehicle step, when the server sends one.
  ActivationStep? get vehicleStep {
    for (final s in steps) {
      if (s.key == 'vehicle') return s;
    }
    return null;
  }

  /// The documents step, when the server sends one.
  ActivationStep? get documentsStep {
    for (final s in steps) {
      if (s.key == 'documents') return s;
    }
    return null;
  }

  ActivationStep? get nextStepRow {
    for (final s in steps) {
      if (s.key == nextStep) return s;
    }
    return null;
  }

  static DriverActivationStatus? parse(Object? raw) {
    if (raw is! Map) return null;
    final steps = <ActivationStep>[];
    final rawSteps = raw['steps'];
    if (rawSteps is List) {
      for (final s in rawSteps) {
        final step = ActivationStep.parse(s);
        if (step != null) steps.add(step);
      }
    }
    final reason = raw['rejection_reason']?.toString().trim();
    final message = raw['message']?.toString().trim() ?? '';
    final next = raw['next_step']?.toString();
    return DriverActivationStatus(
      verificationStatus: raw['verification_status']?.toString(),
      // Strictly `true`: anything else (missing, "true", 1) is not approved.
      canGoOnline: raw['can_go_online'] == true,
      steps: steps,
      nextStep: (next == null || next.isEmpty) ? null : next,
      rejectionReason: (reason == null || reason.isEmpty) ? null : reason,
      message: message.isNotEmpty ? message : defaultMessage,
      onboardingStatus: _str(raw['onboarding_status']),
      onboardingStep: _str(raw['onboarding_step']),
      onboardingStartedAt: _date(raw['onboarding_started_at']),
      onboardingCompletedAt: _date(raw['onboarding_completed_at']),
      firstRideCompletedAt: _date(raw['first_ride_completed_at']),
      photoCheck: _str(raw['photo_check']),
    );
  }

  static String? _str(Object? v) {
    final s = v?.toString().trim();
    return (s == null || s.isEmpty || s == 'null') ? null : s;
  }

  static DateTime? _date(Object? v) {
    final s = _str(v);
    return s == null ? null : DateTime.tryParse(s)?.toLocal();
  }

  static const defaultMessage =
      "We're reviewing your application. We'll let you know as soon as "
      "you're approved.";

  /// An older server without the endpoint (404): not approved, no steps.
  static const legacyServer = DriverActivationStatus(
    canGoOnline: false,
    message: defaultMessage,
    fromServer: false,
  );
}
