import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/Menu/Document/close_sheet.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/home/home.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/Registration/compliance_sheet.dart';
import 'package:riden_driver_app/Registration/registration_sheet.dart';
import 'package:riden_driver_app/Registration/document_pages_sheet.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riden_driver_app/widgets/riden_map_view.dart';
import 'package:riden_driver_app/Registration/document_guideline_sheet.dart';
import 'package:riden_driver_app/Registration/legal_terms_sheet.dart';
import 'package:riden_driver_app/widgets/top_header.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';

import 'package:riden_driver_app/Registration/activation_status_screen.dart';
import 'package:riden_driver_app/Menu/Vehicles/vehicle_documents_sheet.dart';
import 'package:riden_driver_app/auth/driver_enrollment_screen.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_sequence.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/features/onboarding/registration_steps.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/services/staff_messages.dart';
import 'package:riden_driver_app/Menu/Vehicles/add_new_car.dart';
import 'package:riden_driver_app/Menu/Document/document_checklist.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// The driver onboarding sequence: the one screen every entry point (sign-up,
/// enrollment, sign-in, launch, Home's banner, Menu, Go Online) opens while
/// the driver still has steps to do. It shows the steps in one order — city,
/// legal agreements, profile photo, documents, vehicle, then review — with
/// "Step N of M", resumes at the first unfinished step, lets the driver look
/// at finished steps again, and keeps later steps locked until the earlier
/// ones are done. The order and the done flags come from
/// [OnboardingService] (the backend activation status + terms status).
class ComplianceScreen extends StatefulWidget {
  const ComplianceScreen({super.key});

  /// Opens the sequence over the current screen (Home's entry points).
  static Future<void> open() async {
    await Get.to(() => const ComplianceScreen());
  }

  @override
  State<ComplianceScreen> createState() => _ComplianceScreenState();
}

/// Sentinel key for the fixed "Legal Agreements" row, which isn't a
/// document upload at all — it's kept separate from the dynamic checklist.
const String _legalAgreementsKey = RegistrationSteps.legalKey;

class _ComplianceScreenState extends State<ComplianceScreen>
    implements StaffMessageNavigator {
  bool _showRegistration = false;
  bool _showLegalTerms = false;
  final authController = Get.find<AuthController>();

  bool _checklistLoading = true;
  List<Map<String, dynamic>> _checklist = [];
  bool _checklistLoaded = false;
  bool _profilePhotoSubmitted = false;
  final Set<String> _justUploadedDocumentKeys = {};

  /// Terms accepted (server `terms-status`, else the local record when the
  /// server can't be reached).
  bool? _termsAccepted;

  /// The first load decides whether the intro (Compliance Criteria) shows:
  /// only for a driver who hasn't got past the terms yet.
  bool _firstLoadDone = false;

  Worker? _statusWorker;

  @override
  void initState() {
    super.initState();
    _statusWorker = ever<DriverActivationStatus?>(
      DriverActivationService.I.status,
      (_) {
        if (mounted) setState(() {});
      },
    );
    _load();
    // Staff messages: this screen's rows are where the pop-up's buttons go
    // while it is on top.
    StaffMessages.I.attach(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(StaffMessages.I.check());
    });
  }

  @override
  void dispose() {
    StaffMessages.I.detach(this);
    _statusWorker?.dispose();
    super.dispose();
  }

  // ── Staff message pop-up buttons (StaffMessageNavigator) ──
  // The sequence's own rows (a locked one says which step comes first);
  // false sends the action to the Registration list instead.

  /// A driver document's row, or that vehicle's paperwork.
  @override
  bool openDocument(String key, {String? vehicleId}) {
    if (!mounted) return false;
    if (vehicleId != null && vehicleId.isNotEmpty) {
      Get.bottomSheet(
        VehicleDocumentsSheet(vehicleId: vehicleId),
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        enableDrag: false,
      ).then((_) => _afterStepChange());
      return true;
    }
    if (_requirementFor(key) == null) return false;
    return _openRow(key);
  }

  @override
  bool openDocuments() {
    if (!mounted) return false;
    setState(() {
      _showLegalTerms = false;
      _showRegistration = true;
    });
    return true;
  }

  @override
  bool addVehicle() => _openRow(RegistrationSteps.addCarKey);

  @override
  bool profilePhoto() => _openRow(RegistrationSteps.profilePhotoKey);

  @override
  bool legalAgreements() => _openRow(_legalAgreementsKey);

  /// Home owns the bank details sheet.
  @override
  bool bankDetails() {
    Get.offAll(() => const HomeScreen(initialState: DriverState.bankDetails));
    return true;
  }

  /// Home owns the Instant Support chat.
  @override
  bool openSupportChat() {
    Get.offAll(() => const HomeScreen(initialState: DriverState.supportChat));
    return true;
  }

  bool _openRow(String key) {
    if (!mounted) return false;
    if (!_showRegistration) setState(() => _showRegistration = true);
    _onItemTap(key);
    return true;
  }

  List<OnboardingItem> get _items => OnboardingChecklist.items(_checklist);

  Set<String> get _readOnlyRegistrationKeys => {
    ...RegistrationSteps.uploadLockedKeys(_items, DateTime.now()),
    ..._justUploadedDocumentKeys,
    if (_progress.view(OnboardingStep.terms).isFinished)
      RegistrationSteps.legalKey,
    if (_progress.view(OnboardingStep.profilePhoto).isFinished)
      RegistrationSteps.profilePhotoKey,
  };

  /// The sequence, from the backend's activation status, the terms and
  /// (for an older server without a documents step) the checklist.
  OnboardingProgress get _progress => OnboardingService.I.progress(
    termsAccepted: _termsAccepted ?? false,
    documentsUploaded: RegistrationSteps.documentsUploaded(
      _checklistLoaded ? _items : null,
      DateTime.now(),
    ),
    hasProfilePhoto:
        _profilePhotoSubmitted ||
        _justUploadedDocumentKeys.contains(RegistrationSteps.profilePhotoKey) ||
        _items.any(
          (item) =>
              item.key == RegistrationSteps.profilePhotoKey && item.uploaded,
        ),
  );

  Future<void> _load() async {
    // ComplianceScreen can mount immediately at app startup (already-
    // logged-in, not-yet-approved driver) — before AuthController has
    // finished restoring the session from disk. Wait for that first or the
    // requests go out without a token.
    await authController.ready;
    await Future.wait([_loadChecklist(), _refreshProgress()]);
    if (!mounted || _firstLoadDone) return;
    _firstLoadDone = true;
    // Resume: past the terms, skip the intro and show the steps.
    final p = _progress;
    if (p.currentIndex > OnboardingStep.terms.index || !p.driverStepsLeft) {
      setState(() => _showRegistration = true);
    }
  }

  /// Re-reads the activation status and the terms (the single source of
  /// truth for the step order) after anything the driver did.
  Future<void> _refreshProgress() async {
    await OnboardingService.I.refresh();
    bool? terms = OnboardingService.I.terms.value;
    if (terms == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        terms =
            prefs.getBool(OnboardingService.legalAcceptedPreferenceKey) ??
            false;
      } catch (_) {
        terms = false;
      }
    }
    if (mounted) setState(() => _termsAccepted = terms);
  }

  /// Which documents this driver's market requires, from the driver's own
  /// checklist: the server scopes it to the market on the driver's profile
  /// (set from the city picked at signup), so it is right after a relaunch,
  /// a reinstall or a sign-in on a new phone. The same response says what
  /// is already uploaded, which drives the checkmarks.
  Future<void> _loadChecklist() async {
    if (mounted) setState(() => _checklistLoading = true);
    DriverDocumentChecklist? checklist;
    try {
      final res = await authedGet(
        Uri.parse(ApiConstants.driverDocumentsChecklistEndpoint),
      );
      if (res.statusCode == 200) {
        checklist = DriverDocumentChecklist.parse(json.decode(res.body));
      }
    } catch (e) {
      // ignore: avoid_print
      debugLog('[compliance] error: $e');
    }
    if (!mounted) return;
    setState(() {
      if (checklist != null) {
        _checklist = checklist.documents;
        _checklistLoaded = true;
        final now = DateTime.now();
        _justUploadedDocumentKeys.removeWhere((key) {
          final row = _requirementFor(key);
          if (row == null) return false;
          final item = OnboardingItem.fromRow(row);
          return item.uploaded && item.canUpload(now);
        });
      }
      _checklistLoading = false;
    });
  }

  /// The documents step is next but the checklist has no rows (the request
  /// failed): load it again, then open the first document, or say so.
  Future<void> _retryChecklistThenContinue() async {
    await _loadChecklist();
    if (!mounted) return;
    if (_items.isEmpty) {
      RidenSnackbar.warning(
        title: 'Documents did not load',
        message: 'Check your connection and tap Continue again.',
      );
      return;
    }
    _continue();
  }

  /// After an upload, a car or the terms: re-read what the server has — the
  /// checklist, the onboarding progress, AND the activation status. That
  /// last one matters here specifically: the vehicle step's "still needs
  /// documents" reason lives only in [DriverActivationService], and leaving
  /// it stale right after adding a car made the flow re-ask for the car
  /// photo and its documents over and over. Lands the driver back on the
  /// RegistrationSheet list to pick the next item themselves — no
  /// auto-advance, the driver chooses each step one at a time.
  Future<void> _afterStepChange() async {
    await Future.wait([
      _loadChecklist(),
      _refreshProgress(),
      DriverActivationService.I.refresh(),
    ]);
  }

  Future<void> _openVehicleDocuments(String vehicleId) async {
    await Get.bottomSheet<void>(
      VehicleDocumentsSheet(
        vehicleId: vehicleId,
        closeAfterUpload: false,
        showContinueWhenComplete: true,
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      isDismissible: false,
    );
    if (mounted) await _afterStepChange();
  }

  Map<String, dynamic>? _requirementFor(String key) {
    for (final d in _checklist) {
      if (d['key']?.toString() == key) return d;
    }
    return null;
  }

  Map<String, dynamic> _getFlowData(String key) {
    final label = _requirementFor(key)?['label']?.toString() ?? key;
    final description =
        _requirementFor(key)?['description']?.toString() ??
        'Please ensure your document is clear, well-lit, and all four corners are visible for a successful verification.';
    return {
      'label': label,
      'guidelineTitle': label,
      'description': description,
      'buttonText': 'Continue',
      'illustration': 'assets/images/RIDEN.png',
      'allowGallery': true,
      'confirmationTitle': 'Want to use this Photo?',
      'submitText': 'Submit',
      'retakeText': 'Retake',
    };
  }

  /// A row was tapped: open it if it is a finished step or the current one,
  /// otherwise say which step comes first.
  void _onItemTap(String key) {
    // Not needed for this driver: read-only.
    if (_requirementFor(key)?['exempt'] == true) return;
    final progress = _progress;
    final step = RegistrationSteps.stepOf(key);
    if (!progress.canOpen(step)) {
      RidenSnackbar.warning(
        title: 'Finish the earlier steps first',
        message:
            'You are on ${progress.progressLabel.toLowerCase()}: '
            '${progress.current.title}.',
      );
      return;
    }
    if (_readOnlyRegistrationKeys.contains(key)) return;
    _startDocumentFlow(key);
  }

  /// "Continue": the first unfinished step, or — when every driver step is
  /// done — wrap up.
  void _continue() {
    final key = RegistrationSteps.resumeKey(_progress, _items, DateTime.now());
    if (key == null) {
      unawaited(_finishRegistration());
    } else {
      _startDocumentFlow(key);
    }
  }

  void _continueFromCriteria() {
    setState(() {
      _showRegistration = _termsAccepted == true;
      _showLegalTerms = _termsAccepted != true;
    });
  }

  /// Every driver step is submitted. Re-check the server so activation status
  /// is current before showing Approval Status; Home is only for activated
  /// drivers.
  Future<void> _finishRegistration() async {
    await DriverActivationService.I.refresh();
    if (!mounted) return;
    unawaited(_showApprovalFlow());
  }

  void _startDocumentFlow(String key) {
    if (_requirementFor(key)?['exempt'] == true) {
      RidenSnackbar.success(
        title: 'Not needed for you',
        message: "Riden doesn't need this document from you.",
      );
      return;
    }
    if (key == RegistrationSteps.documentsStepKey) {
      unawaited(_retryChecklistThenContinue());
      return;
    }
    if (key == RegistrationSteps.cityKey ||
        key == RegistrationSteps.profilePhotoKey) {
      _openSignUpStep(key);
      return;
    }
    if (key == _legalAgreementsKey) {
      setState(() => _showLegalTerms = true);
      return;
    }
    if (key == RegistrationSteps.addCarKey) {
      // The vehicle step's own why (Item 9): a car already added only needs
      // its paperwork, a rejected one needs support, one in review / done
      // needs nothing — never a second "Add a Car".
      final vehicle = DriverActivationService.I.status.value?.vehicleStep;
      if (vehicle != null && vehicle.needsDriver) {
        if (vehicle.reason == ActivationStep.vehicleReasonDocuments &&
            vehicle.vehicleId != null) {
          Get.bottomSheet(
            VehicleDocumentsSheet(
              vehicleId: vehicle.vehicleId!,
              closeAfterUpload: true,
            ),
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            enableDrag: false,
          ).then((_) => _afterStepChange());
          return;
        }
        if (vehicle.reason == ActivationStep.vehicleReasonRejected) {
          Get.offAll(() => const HomeScreen(initialState: DriverState.support));
          return;
        }
      }
      if (_progress.view(OnboardingStep.vehicle).isFinished) {
        RidenSnackbar.success(
          title: 'Vehicle added',
          message: 'You can manage it from Menu › Vehicles.',
        );
        return;
      }
      Get.bottomSheet(
        Builder(
          builder: (sheetContext) => AddNewCarSheet(
            onHomePressed: () {},
            onMenuPressed: () {},
            // Not Get.back(): a validation-error snackbar (shown by the form
            // itself) can still be up when the driver taps back, and
            // Get.back() closes that snackbar instead of this sheet — the
            // same failure mode documented in close_sheet.dart.
            onBackPressed: () {
              if (sheetContext.mounted) closeSheetRoute(sheetContext);
            },
            onActionPressed: () {},
            currentActionText: 'Add Car',
            onSuccess: () {
              // Pop the form without closing a snackbar or the page beneath.
              if (sheetContext.mounted) closeSheetRoute(sheetContext);
              final vehicleId =
                  Get.find<VehicleController>().lastCreatedVehicleId.value;
              if (vehicleId.isEmpty) {
                RidenSnackbar.error(
                  title: 'Vehicle documents unavailable',
                  message:
                      'The car was saved, but its documents could not be opened.',
                );
                unawaited(_afterStepChange());
                return;
              }
              RidenSnackbar.success(
                title: 'Success',
                message: 'Vehicle added successfully',
              );
              unawaited(_openVehicleDocuments(vehicleId));
            },
          ),
        ),
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
      );
      return;
    }

    final data = _getFlowData(key);

    Get.bottomSheet(
      Builder(
        builder: (sheetContext) => DocumentGuidelineSheet(
          title: data['guidelineTitle'],
          description: data['description'],
          buttonText: data['buttonText'],
          illustrationAsset: data['illustration'],
          onContinue: () {
            closeSheetRoute(sheetContext);
            _showUploadStep(key);
          },
        ),
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
    );
  }

  /// City (and optionally the profile photo) are given at sign-up. An
  /// auto-enrolled account gives the city on the enrollment screen;
  /// otherwise the city is set by support (the backend's `market` step).
  /// A photo skipped at sign-up is taken here, before documents and vehicle.
  void _openSignUpStep(String key) {
    final city = key == RegistrationSteps.cityKey;
    final view = _progress.view(
      city ? OnboardingStep.city : OnboardingStep.profilePhoto,
    );
    if (authController.needsDriverOnboarding.value) {
      Get.offAll(() => const DriverEnrollmentScreen());
      return;
    }
    if (view.isFinished) {
      RidenSnackbar.success(
        title: city ? 'City set' : 'Profile photo added',
        message: city
            ? 'Contact support if you need to change your city.'
            : 'You can change your photo from Account.',
      );
      return;
    }
    if (!city) {
      // Added later (signed up without one): take it right here.
      unawaited(_addProfilePhoto());
      return;
    }
    Get.offAll(() => const HomeScreen(initialState: DriverState.support));
  }

  /// The live profile photo the driver skipped at sign-up. A first photo is
  /// applied at once (no admin review); it is required before documents.
  Future<void> _addProfilePhoto() async {
    final XFile? image = await ImagePicker().pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.front,
    );
    if (image == null) return;
    final ok = await authController.updateProfilePhoto(image.path);
    if (!ok) return;
    if (mounted) setState(() => _profilePhotoSubmitted = true);
    await _afterStepChange();
  }

  /// Every page of the document (Front and Back first when the requirement
  /// names them), one Submit. The instant check of page 1 runs as it is
  /// added (advice only); the upload carries its qc_token.
  void _showUploadStep(String key) {
    final data = _getFlowData(key);
    showDocumentPagesSheet(
      title: 'Upload ${data['label']}',
      documentType: key,
      row: _requirementFor(key),
      allowGallery: data['allowGallery'],
      upload: (s) => authController.uploadDocumentPages(
        key,
        s.pages,
        qcToken: s.qcToken,
        pageLabels: s.labels,
        expiryDate: s.expiryDate,
      ),
      onUploaded: () {
        if (mounted) {
          setState(() {
            _justUploadedDocumentKeys.add(key);
            if (key == RegistrationSteps.profilePhotoKey) {
              _profilePhotoSubmitted = true;
            }
          });
        }
        RidenSnackbar.success(
          title: 'Success',
          message: '${data['label']} uploaded successfully',
        );
        unawaited(_afterStepChange());
      },
    );
  }

  /// Back from the intro: activated drivers can return Home; others stay in
  /// the required onboarding sequence.
  void _leave() {
    if (!_progress.activated) return;
    if (Navigator.of(context).canPop()) {
      Get.back();
    } else {
      Get.offAll(() => const HomeScreen());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // 🗺️ Full-screen Google Map background
          const Positioned.fill(child: RidenMapView()),

          // Semi-transparent overlay for readability
          Positioned.fill(
            child: Container(color: Colors.black.withValues(alpha: 0.15)),
          ),

          // Header — active-ride-style top bar (back arrow + notification icon)
          // on both the Compliance and Registration sheets. The Legal Terms
          // sheet keeps its own header.
          if (!_showLegalTerms)
            Positioned(
              top: 30.h,
              left: 0,
              right: 0,
              child: SafeArea(
                child: RidenTopBar(
                  onBack: () {
                    if (_showRegistration) {
                      // From Registration, step back to the Compliance sheet.
                      setState(() => _showRegistration = false);
                    } else {
                      // From Compliance, leave the screen.
                      _leave();
                    }
                  },
                ),
              ),
            )
          else
            const TopHeader(showBackButton: false),

          // Bottom Sheet (Integrated into the screen for persistent background)
          Align(
            alignment: Alignment.bottomCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              transitionBuilder: (Widget child, Animation<double> animation) {
                return SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 1),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                );
              },
              child: _showLegalTerms
                  ? LegalTermsSheet(
                      key: const ValueKey('LegalTermsSheet'),
                      onAccept: () async {
                        // LegalTermsSheet saved it on the server.
                        await OnboardingService.I.recordTermsAccepted();
                        setState(() {
                          _termsAccepted = true;
                          _showLegalTerms = false;
                          _showRegistration = true;
                        });
                        RidenSnackbar.success(
                          title: 'Success',
                          message: 'Legal Agreement Accepted',
                        );
                        unawaited(_afterStepChange());
                      },
                      onBack: () => setState(() => _showLegalTerms = false),
                    )
                  : _showRegistration
                  ? RegistrationSheet(
                      key: const ValueKey('RegistrationSheet'),
                      documents: _checklist,
                      loading: _checklistLoading,
                      completedItems: RegistrationSteps.completed(
                        _progress,
                        _items,
                        DateTime.now(),
                      ),
                      lockedKeys: RegistrationSteps.lockedKeys(
                        _progress,
                        _items,
                      ),
                      progressLabel: RegistrationSteps.progressLabel(_progress),
                      readOnlyKeys: _readOnlyRegistrationKeys,
                      isContinueEnabled: true,
                      onContinue: _continue,
                      onItemTap: _onItemTap,
                      onDismiss: () =>
                          setState(() => _showRegistration = false),
                    )
                  : ComplianceSheet(
                      key: const ValueKey('ComplianceSheet'),
                      onContinue: _continueFromCriteria,
                      onDismiss: _leave,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// Every driver step is done: open the Approval status screen (K0-1). It
  /// shows the server's activation checklist (✅ ⏳ ❌) and the next action,
  /// polls while open, and says "You Are Approved" only when the server's
  /// `can_go_online` is true.
  Future<void> _showApprovalFlow() async {
    final action = await ActivationStatusScreen.open(lockUntilActivated: true);
    if (!mounted) return;
    switch (action) {
      case ActivationAction.openDocuments:
      case ActivationAction.addVehicle:
      case ActivationAction.continueOnboarding:
        // Back into the sequence, at its first unfinished step (the same
        // one the status screen pointed at).
        setState(() => _showRegistration = true);
        await _refreshProgress();
        if (mounted && _progress.driverStepsLeft) _continue();
      case ActivationAction.editProfile:
        Get.offAll(() => const HomeScreen(initialState: DriverState.account));
      case ActivationAction.contactSupport:
        Get.offAll(() => const HomeScreen(initialState: DriverState.support));
      case ActivationAction.goOnline:
        _goToOnlineState();
      case ActivationAction.done:
        _goToOnlineState();
      case ActivationAction.photoCheck:
        // Home owns the photo check (it opens on the next Go Online).
        Get.offAll(() => const HomeScreen(initialState: DriverState.offline));
      case ActivationAction.openVehicleDocuments:
        // That vehicle's paperwork (Item 9 N3), not a second "Add vehicle".
        final vehicleId =
            DriverActivationService.I.status.value?.vehicleStep?.vehicleId;
        if (vehicleId == null) {
          setState(() => _showRegistration = true);
        } else {
          await Get.bottomSheet(
            VehicleDocumentsSheet(vehicleId: vehicleId),
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            enableDrag: false,
          );
          unawaited(_afterStepChange());
        }
      case ActivationAction.bankDetails:
        // Home owns the bank details sheet (needed before the first payout).
        Get.offAll(
          () => const HomeScreen(initialState: DriverState.bankDetails),
        );
      case ActivationAction.none:
        if (_progress.activated) {
          Get.offAll(() => const HomeScreen());
        } else {
          setState(() => _showRegistration = true);
        }
    }
  }

  void _goToOnlineState() {
    // Only reached from the status screen's "Go Online" — i.e. the server
    // said can_go_online (DriverActivationService stored it).
    Get.offAll(() => const HomeScreen(initialState: DriverState.offline));
    RidenSnackbar.success(
      title: 'Approved!',
      message: 'Press Go Online to start your first trip.',
    );
  }
}
