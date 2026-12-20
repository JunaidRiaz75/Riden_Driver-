import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:riden_driver_app/Registration/document_guideline_sheet.dart';
import 'package:riden_driver_app/Registration/document_pages_sheet.dart';
import 'package:riden_driver_app/Registration/status_popup.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/services/missing_document_finder.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';

/// What the driver chose on the status screen; the screen that opened it
/// does the navigation (Home owns Documents / vehicles / support).
enum ActivationAction {
  none,
  openDocuments,
  addVehicle,
  editProfile,
  contactSupport,
  goOnline,

  /// Item 3 photo lock: open the live-selfie check.
  photoCheck,

  /// The vehicle step's paperwork: open that vehicle's documents sheet
  /// (the id is the status's `vehicleStep.vehicleId`).
  openVehicleDocuments,

  /// The non-blocking bank details step: open the bank details sheet.
  bankDetails,

  /// The activated driver's status screen is finished; return to Home.
  done,

  /// The onboarding sequence's first unfinished step is one the server's
  /// checklist doesn't name (the legal agreements): open the sequence.
  continueOnboarding,
}

/// "Approval status" (K0-1): the activation checklist from
/// GET /drivers/me/activation-status with ✅ ⏳ ❌, what to do next, and —
/// only when the server says `can_go_online` — "You Are Approved".
///
/// Polls every [pollEvery] while open and not yet decided; a push
/// refreshes the same service, so the screen updates either way. Rejected
/// documents can be retaken here without returning to registration.
class ActivationStatusScreen extends StatefulWidget {
  const ActivationStatusScreen({
    super.key,
    this.pollEvery = const Duration(seconds: 15),
    this.lockUntilActivated = false,
    this.onAction,
  });

  /// Null turns polling off (tests).
  final Duration? pollEvery;

  /// Entry-point guard: keep unactivated drivers on this screen.
  final bool lockUntilActivated;

  /// Handles an action when this screen is the app's root route.
  final ValueChanged<ActivationAction>? onAction;

  /// Opens the screen; resolves to what the driver chose.
  static Future<ActivationAction> open({
    bool lockUntilActivated = false,
  }) async {
    final r = await Get.to<ActivationAction>(
      () => ActivationStatusScreen(lockUntilActivated: lockUntilActivated),
    );
    return r ?? ActivationAction.none;
  }

  @visibleForTesting
  static Future<List<Map<String, dynamic>>?> Function()
  loadActionableDocuments = MissingDocumentFinder.actionableDocuments;

  @override
  State<ActivationStatusScreen> createState() => _ActivationStatusScreenState();
}

class _ActivationStatusScreenState extends State<ActivationStatusScreen> {
  final _service = DriverActivationService.I;
  Timer? _poll;
  Worker? _worker;
  bool _loading = false;
  bool _failed = false;
  bool _approvedShown = false;
  bool _reuploadLoading = false;
  bool _reuploadFailed = false;
  bool _reuploadLoaded = false;
  bool _reloadReuploadAfterCurrent = false;
  List<Map<String, dynamic>> _reuploadDocuments = const [];

  @override
  void initState() {
    super.initState();
    // Seen approved already on open: no popup, the inline card says so.
    _approvedShown = _service.status.value?.canGoOnline == true;
    _worker = ever<DriverActivationStatus?>(_service.status, _onStatus);
    _refresh();
    final every = widget.pollEvery;
    if (every != null) {
      _poll = Timer.periodic(every, (_) {
        final s = _service.status.value;
        if (s != null && (s.canGoOnline || s.isRejected)) return;
        _refresh();
      });
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _worker?.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool reloadDocuments = false}) async {
    if (mounted) setState(() => _loading = true);
    final s = await _service.refresh();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = s == null && _service.status.value == null;
    });
    await _loadReuploadDocuments(
      s ?? _service.status.value,
      force: reloadDocuments,
    );
  }

  void _onStatus(DriverActivationStatus? s) {
    if (!mounted) return;
    setState(() {});
    unawaited(_loadReuploadDocuments(s));
    if (s != null && s.canGoOnline && !_approvedShown) {
      _approvedShown = true;
      _poll?.cancel();
      _showApproved();
    }
  }

  /// "You Are Approved" — only ever from a server `can_go_online: true`.
  void _showApproved() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatusPopup(
        key: const Key('activation-approved-popup'),
        status: ApprovalStatus.approved,
        onAction: () {
          Navigator.pop(ctx);
          _finish(ActivationAction.goOnline);
        },
      ),
    );
  }

  void _finish(ActivationAction action) {
    if (!mounted) return;
    if (widget.lockUntilActivated &&
        _service.status.value?.canGoOnline != true) {
      return;
    }
    final onAction = widget.onAction;
    if (onAction != null) {
      onAction(action);
      return;
    }
    Navigator.of(context).pop(action);
  }

  bool _needsDocumentResubmission(DriverActivationStatus? status) =>
      status != null &&
      !status.canGoOnline &&
      !status.isRejected &&
      (status.documentsStep?.needsDriver == true ||
          status.vehicleStep?.needsDriver == true);

  bool _showDocumentRetake(DriverActivationStatus? status) =>
      _reuploadDocuments.isNotEmpty ||
      (_reuploadLoading && _needsDocumentResubmission(status)) ||
      (_reuploadFailed &&
          status?.onboardingStatus ==
              DriverActivationStatus.onboardingUnderReview &&
          _needsDocumentResubmission(status));

  Future<void> _loadReuploadDocuments(
    DriverActivationStatus? status, {
    bool force = false,
  }) async {
    if (!mounted) return;
    if (!_needsDocumentResubmission(status)) {
      if (_reuploadLoaded || _reuploadDocuments.isNotEmpty || _reuploadFailed) {
        setState(() {
          _reuploadDocuments = const [];
          _reuploadFailed = false;
          _reuploadLoaded = false;
          _reloadReuploadAfterCurrent = false;
        });
      }
      return;
    }
    if (_reuploadLoading) {
      if (force) _reloadReuploadAfterCurrent = true;
      return;
    }
    if (_reuploadLoaded && !force) return;
    setState(() {
      _reuploadLoading = true;
      _reuploadFailed = false;
    });
    List<Map<String, dynamic>>? documents;
    try {
      documents = await ActivationStatusScreen.loadActionableDocuments();
    } catch (_) {
      documents = null;
    }
    if (!mounted) return;
    if (!_needsDocumentResubmission(_service.status.value)) {
      setState(() {
        _reuploadLoading = false;
        _reuploadFailed = false;
        _reuploadLoaded = false;
        _reuploadDocuments = const [];
      });
      return;
    }
    setState(() {
      _reuploadLoading = false;
      _reuploadFailed =
          documents == null ||
          (documents.isEmpty &&
              status?.onboardingStatus ==
                  DriverActivationStatus.onboardingUnderReview);
      _reuploadLoaded = true;
      _reuploadDocuments = documents ?? const [];
    });
    if (_reloadReuploadAfterCurrent) {
      _reloadReuploadAfterCurrent = false;
      unawaited(_loadReuploadDocuments(_service.status.value, force: true));
    }
  }

  void _startDocumentRetake(Map<String, dynamic> document) {
    final key = document['key']?.toString() ?? '';
    if (key.isEmpty ||
        !OnboardingItem.fromRow(document).canUpload(DateTime.now())) {
      return;
    }
    final label = document['label']?.toString() ?? key;
    final vehicleId = document['_vehicle_id']?.toString();
    final rejection = document['rejection_reason']?.toString().trim() ?? '';
    final description = [
      if (rejection.isNotEmpty) 'Please fix: $rejection',
      if (document['description']?.toString().trim().isNotEmpty == true)
        document['description'].toString().trim()
      else
        'Please ensure your document is clear, well-lit, and all four corners are visible.',
    ].join('\n\n');

    Get.bottomSheet(
      DocumentGuidelineSheet(
        title: label,
        description: description,
        buttonText: 'Retake',
        onContinue: () {
          Get.back();
          final auth = Get.find<AuthController>();
          showDocumentPagesSheet(
            title: 'Upload $label',
            documentType: key,
            vehicleId: vehicleId,
            row: document,
            upload: (submission) => vehicleId == null
                ? auth.uploadDocumentPages(
                    key,
                    submission.pages,
                    qcToken: submission.qcToken,
                    pageLabels: submission.labels,
                    expiryDate: submission.expiryDate,
                  )
                : auth.uploadVehicleDocumentPages(
                    vehicleId,
                    key,
                    submission.pages,
                    pageLabels: submission.labels,
                    expiryDate: submission.expiryDate,
                  ),
            onUploaded: () {
              RidenSnackbar.success(
                title: 'Uploaded',
                message: "$label is in. We'll review it shortly.",
              );
              unawaited(_refreshAfterDocumentUpload());
            },
          );
        },
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
    );
  }

  Future<void> _refreshAfterDocumentUpload() async {
    final status = await _service.refresh();
    await _loadReuploadDocuments(status ?? _service.status.value, force: true);
  }

  /// The one button under the steps, from the server's `next_step`.
  ({String label, ActivationAction action})? _nextAction(
    DriverActivationStatus s,
  ) {
    if (s.canGoOnline) {
      if (widget.lockUntilActivated) return null;
      return (label: 'Go Online', action: ActivationAction.goOnline);
    }
    if (_showDocumentRetake(s)) return null;
    if (widget.lockUntilActivated) return null;
    // An activated driver held by the photo check (`next_step: photo_check`).
    if (s.nextStep == 'photo_check' && s.nextStepRow == null) {
      return switch (s.photoCheck) {
        'suspended' => (
          label: 'Contact support',
          action: ActivationAction.contactSupport,
        ),
        'pending_review' || null => null,
        _ => (
          label: 'Take the photo check',
          action: ActivationAction.photoCheck,
        ),
      };
    }

    if (s.isRejected) {
      return (
        label: 'Contact support',
        action: ActivationAction.contactSupport,
      );
    }
    // The one onboarding order (OnboardingService): when its first
    // unfinished step isn't the server's next step (the terms come before
    // the documents and aren't an activation step), resume the sequence
    // rather than jump ahead.
    final progress = OnboardingService.I.progress(activation: s);
    if (progress.gates &&
        progress.driverStepsLeft &&
        progress.current.serverKey != s.nextStep) {
      return (
        label: 'Continue setup',
        action: ActivationAction.continueOnboarding,
      );
    }
    final next = s.nextStepRow;
    // The driver has submitted everything and is waiting for activation.
    // Keep this screen open; Done is only available after activation.
    if (next == null || !next.needsDriver) {
      return null;
    }
    return switch (next.key) {
      'documents' => (
        label: 'Open Documents',
        action: ActivationAction.openDocuments,
      ),
      'vehicle' => _vehicleAction(next),
      'bank_details' => (
        label: 'Add bank details',
        action: ActivationAction.bankDetails,
      ),
      'profile_photo' => (
        label: 'Add profile photo',
        action: ActivationAction.editProfile,
      ),
      'market' => (
        label: 'Contact support',
        action: ActivationAction.contactSupport,
      ),
      'photo_check' =>
        s.photoCheck == 'suspended'
            ? (
                label: 'Contact support',
                action: ActivationAction.contactSupport,
              )
            : (
                label: 'Take the photo check',
                action: ActivationAction.photoCheck,
              ),
      _ => null,
    };
  }

  /// The vehicle step's button from its `reason`: that vehicle's paperwork,
  /// support for a rejected vehicle, else "Add vehicle" (also an older
  /// server that sends no reason).
  static ({String label, ActivationAction action}) _vehicleAction(
    ActivationStep step,
  ) {
    if (step.reason == ActivationStep.vehicleReasonDocuments &&
        step.vehicleId != null) {
      return (
        label: 'Upload vehicle documents',
        action: ActivationAction.openVehicleDocuments,
      );
    }
    if (step.reason == ActivationStep.vehicleReasonRejected) {
      return (
        label: 'Contact support',
        action: ActivationAction.contactSupport,
      );
    }
    return (label: 'Add vehicle', action: ActivationAction.addVehicle);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : Colors.black;
    final muted = dark ? Colors.white.withValues(alpha: 0.6) : Colors.black54;
    final s = _service.status.value;
    return PopScope(
      canPop: !widget.lockUntilActivated,
      child: Scaffold(
        backgroundColor: dark ? RidenColors.backgroundBase : Colors.white,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(8.w, 8.h, 16.w, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Approval status',
                        style: AppTypography.h3(fg),
                      ),
                    ),
                    if (_loading)
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: muted,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => _refresh(reloadDocuments: true),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 24.h),
                    children: [
                      if (s == null)
                        _empty(fg, muted)
                      else ...[
                        _header(s, fg, muted),
                        SizedBox(height: 20.h),
                        for (final step in s.steps) _stepRow(step, fg, muted),
                        if (_showDocumentRetake(s)) ...[
                          SizedBox(height: 16.h),
                          _documentResubmissionSection(fg, muted),
                        ],
                        if (_nextAction(s) case final next?) ...[
                          SizedBox(height: 24.h),
                          CustomButton(
                            key: const Key('activation-next-action'),
                            text: next.label,
                            // Go Online and Done both end the screen on a
                            // positive note, so both get the solid blue
                            // treatment — the plain outline style this used to
                            // fall back to read as too weak for the final step
                            // of the whole sequence.
                            isBlue:
                                next.action == ActivationAction.goOnline ||
                                next.action == ActivationAction.done ||
                                next.action == ActivationAction.none,
                            onPressed: () => _finish(next.action),
                          ),
                        ],
                        if (s.canGoOnline) ...[
                          SizedBox(height: 8.h),
                          TextButton(
                            key: const Key('activation-done'),
                            onPressed: () => _finish(ActivationAction.done),
                            child: Text(
                              'Done',
                              style: AppTypography.bodyMedium(
                                fg,
                              ).copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                        // Bank details never block going online, so they are
                        // never the main button; offered here instead.
                        if (!widget.lockUntilActivated &&
                            s.bankDetailsNeeded &&
                            !s.isRejected &&
                            _nextAction(s)?.action !=
                                ActivationAction.bankDetails) ...[
                          SizedBox(height: 12.h),
                          TextButton(
                            key: const Key('activation-bank-details'),
                            onPressed: () =>
                                _finish(ActivationAction.bankDetails),
                            child: Text(
                              'Add bank details',
                              style: AppTypography.bodyMedium(
                                fg,
                              ).copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _documentResubmissionSection(Color fg, Color muted) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Documents to retake',
          key: const Key('activation-reupload-title'),
          style: AppTypography.bodyLarge(
            fg,
          ).copyWith(fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 6.h),
        Text(
          'An item needs an update before review can continue. Retake and upload it here.',
          style: AppTypography.bodyMedium(muted),
        ),
        if (_reuploadLoading) ...[
          SizedBox(height: 12.h),
          const Center(child: CircularProgressIndicator()),
        ],
        if (_reuploadFailed) ...[
          SizedBox(height: 8.h),
          Text(
            "Couldn't load the documents to retake. Pull down to try again.",
            key: const Key('activation-reupload-error'),
            style: AppTypography.bodySmall(RidenColors.brandRed),
          ),
        ],
        for (final document in _reuploadDocuments)
          Padding(
            padding: EdgeInsets.only(top: 10.h),
            child: OutlinedButton.icon(
              key: Key(
                'activation-retake-${document['_vehicle_id'] ?? 'driver'}-${document['key']}',
              ),
              onPressed: () => _startDocumentRetake(document),
              icon: const Icon(Icons.refresh),
              label: Text('Retake ${document['label'] ?? document['key']}'),
            ),
          ),
      ],
    );
  }

  Widget _empty(Color fg, Color muted) {
    return Padding(
      padding: EdgeInsets.only(top: 40.h),
      child: Column(
        children: [
          if (!_failed) const CircularProgressIndicator(),
          if (_failed) ...[
            Text(
              "Couldn't load your approval status.",
              key: const Key('activation-error'),
              style: AppTypography.bodyLarge(fg),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 8.h),
            Text(
              'Check your connection and pull down to try again.',
              style: AppTypography.bodyMedium(muted),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  Widget _header(DriverActivationStatus s, Color fg, Color muted) {
    final (IconData icon, Color color, String title) = s.canGoOnline
        ? (Icons.check, RidenColors.successGreen, "You're approved")
        : s.isRejected
        ? (Icons.close, RidenColors.brandRed, 'Application not approved')
        : s.photoCheck != null
        ? (
            Icons.photo_camera_front_outlined,
            RidenColors.warningYellow,
            s.onboardingHeadline,
          )
        : (Icons.access_time, RidenColors.primaryBlue, 'Waiting for approval');
    final next = s.nextStepRow;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.2),
            shape: BoxShape.circle,
            border: Border.all(color: color.withValues(alpha: 0.5), width: 2),
          ),
          child: Icon(icon, color: color, size: 24),
        ),
        SizedBox(width: 14.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                key: const Key('activation-title'),
                style: AppTypography.bodyLarge(
                  fg,
                ).copyWith(fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 6.h),
              _onboardingPill(s),
              if (OnboardingService.I.progress(activation: s) case final p
                  when p.gates) ...[
                SizedBox(height: 6.h),
                Text(
                  '${p.progressLabel} · ${p.current.title}',
                  key: const Key('activation-progress'),
                  style: AppTypography.bodySmall(muted),
                ),
              ],
              if (next != null && !s.canGoOnline) ...[
                SizedBox(height: 6.h),
                Text(
                  next.needsDriver
                      ? 'Next step: ${next.label}'
                      : 'Now: ${next.label} (in review)',
                  key: const Key('activation-next-step'),
                  style: AppTypography.bodyMedium(
                    fg,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ],
              SizedBox(height: 6.h),
              Text(
                s.message,
                key: const Key('activation-message'),
                style: AppTypography.bodyMedium(muted).copyWith(height: 1.4),
              ),
              if (s.isRejected && s.rejectionReason != null) ...[
                SizedBox(height: 6.h),
                Text(
                  'Reason: ${s.rejectionReason}',
                  key: const Key('activation-rejection-reason'),
                  style: AppTypography.bodyMedium(fg),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Onboarding status (Phase K Item 4) as a small pill.
  static (String, Color) onboardingLabel(String status) => switch (status) {
    DriverActivationStatus.onboardingIncomplete => (
      'Onboarding: action needed',
      RidenColors.warningYellow,
    ),
    DriverActivationStatus.onboardingUnderReview => (
      'Onboarding: in review',
      RidenColors.accentCyan,
    ),
    DriverActivationStatus.onboardingApproved => (
      'Onboarding: approved',
      RidenColors.successGreen,
    ),
    DriverActivationStatus.onboardingActive => (
      'Onboarding: complete',
      RidenColors.successGreen,
    ),
    DriverActivationStatus.onboardingRejected => (
      'Onboarding: not approved',
      RidenColors.brandRed,
    ),
    _ => ('Onboarding', RidenColors.accentCyan),
  };

  Widget _onboardingPill(DriverActivationStatus s) {
    final (text, color) = onboardingLabel(s.effectiveOnboardingStatus);
    return Container(
      key: const Key('activation-onboarding-status'),
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Text(text, style: AppTypography.label(color)),
    );
  }

  Widget _stepRow(ActivationStep step, Color fg, Color muted) {
    final highlight = step.needsDriver && step.blocking;
    return Padding(
      key: Key('activation-step-${step.key}'),
      padding: EdgeInsets.symmetric(vertical: 8.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: switch (step.state) {
              ActivationStep.stateDone => 'Done',
              ActivationStep.stateActionNeeded => 'Needs your action',
              _ => 'In review',
            },
            child: Text(step.emoji, style: const TextStyle(fontSize: 18)),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.label,
                  style: AppTypography.bodyLarge(fg).copyWith(
                    fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (step.detail != null)
                  Padding(
                    padding: EdgeInsets.only(top: 2.h),
                    child: Text(
                      step.detail!,
                      style: AppTypography.bodySmall(
                        highlight ? RidenColors.warningYellow : muted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
