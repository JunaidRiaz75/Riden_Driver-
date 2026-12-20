import 'dart:async';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/auth/signup_otp_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riden_driver_app/widgets/driver_avatar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/services/country_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/Menu/Account/email_verification_sheet.dart';
import 'package:riden_driver_app/Menu/Account/licence_number_field.dart';

class AccountSheet extends StatefulWidget {
  final String driverName;
  final String driverImage;
  final String email;
  final String phone;
  final VoidCallback onHomePressed;
  final VoidCallback onBackPressed;
  final String currentActionText;
  final VoidCallback onActionPressed;
  final VoidCallback onMenuPressed;
  final Function(String) onNameUpdated;
  final Function(String) onImageUpdated;

  /// Name is no longer directly editable — this opens the Support request
  /// flow (pre-filled) instead of letting the driver submit a new name here.
  final VoidCallback onRequestNameChange;

  const AccountSheet({
    super.key,
    required this.driverName,
    required this.driverImage,
    required this.email,
    required this.phone,
    required this.onHomePressed,
    required this.onBackPressed,
    required this.currentActionText,
    required this.onActionPressed,
    required this.onMenuPressed,
    required this.onNameUpdated,
    required this.onImageUpdated,
    required this.onRequestNameChange,
  });

  @override
  State<AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<AccountSheet>
    with WidgetsBindingObserver {
  late TextEditingController _nameController;
  late TextEditingController _emailController;
  late TextEditingController _phoneController;
  late TextEditingController _genderController;
  bool _isUpdatingEmail = false;
  // True while the OTP-verified phone change is being submitted/refreshed —
  // separate from the email request flow, since this runs from its own
  // flow (tap phone -> enter new number -> OTP).
  bool _isUpdatingPhone = false;
  // Same auto-detection as the signup screen (GPS if already granted, else
  // device locale/region, else Canada) — many countries share a dial code
  // (e.g. +1 is USA, Canada AND Jamaica), so guessing the country from the
  // saved number's prefix is unreliable; detecting the device's real current
  // country is the correct signal here, same as at signup.
  Country _selectedCountry = CountryService.fallback;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.driverName);
    _emailController = TextEditingController(text: widget.email);
    _phoneController = TextEditingController(text: widget.phone);
    final savedGender = Get.find<AuthController>().userGender.value.trim();
    _genderController = TextEditingController(
      text: savedGender.isEmpty
          ? ''
          : savedGender[0].toUpperCase() +
                savedGender.substring(1).toLowerCase(),
    );

    CountryService.detect().then((country) {
      if (mounted) setState(() => _selectedCountry = country);
    });

    WidgetsBinding.instance.addObserver(this);
    // Catches the case where the driver verified on another device, or where
    // the sheet was closed before they tapped the link.
    _refreshVerification();
    // Populates the "<Field> change pending review" badges below for any
    // gated edit (name/email/phone) an admin hasn't reviewed yet.
    Get.find<AuthController>().fetchChangeRequests();
  }

  @override
  void didUpdateWidget(covariant AccountSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.email != widget.email) {
      _emailController.text = widget.email;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The driver comes back from their mail app after tapping the link. Ask
    // Firebase + backend again so the badge flips without any tap.
    if (state == AppLifecycleState.resumed) _refreshVerification();
  }

  Future<void> _refreshVerification() async {
    final authController = Get.find<AuthController>();
    // Runs even when the saved flag says verified: checkEmailVerification also
    // CLEARS a stale yes when Firebase says the mailbox is not verified, which
    // is how a wrongly-marked driver gets corrected.
    if (FirebaseAuth.instance.currentUser == null) return;
    final verified = await authController.checkEmailVerification();
    if (mounted) setState(() {});
    if (verified && mounted) {
      // The address may have changed to the one just confirmed.
      _emailController.text = authController.userEmail.value;
      setState(() {});
    }
  }

  /// Firebase revokes every token when an email is CHANGED (the old
  /// verifyBeforeUpdateEmail flow did exactly that), which signs the driver
  /// out of Firebase while our own backend session stays valid. Nothing
  /// email-related can work in that state, so re-establish it with the phone
  /// OTP the driver already uses — no new account or number needed.
  Future<bool> _ensureFirebaseSession() async {
    if (FirebaseAuth.instance.currentUser != null) return true;

    final authController = Get.find<AuthController>();
    final saved = authController.userPhone.value.trim();
    final digits = saved.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      RidenSnackbar.error(
        title: 'Phone Required',
        message: 'We need your phone number to confirm it is you.',
      );
      return false;
    }
    final phone = saved.startsWith('+')
        ? saved
        : _selectedCountry.toE164(saved);

    RidenSnackbar.warning(
      title: 'Confirm It Is You',
      message: 'Enter the code we just sent to $phone to continue.',
    );

    var confirmed = false;
    await Get.to(
      () => SignupOtpScreen(
        phoneNumber: phone,
        onVerified: () {
          confirmed = true;
          Get.back();
        },
      ),
    );
    return confirmed;
  }

  Future<void> _startEmailVerification() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      Get.snackbar('Error', 'Enter a valid email first');
      return;
    }
    final authController = Get.find<AuthController>();

    if (!await _ensureFirebaseSession()) return;

    // The mailbox may already be verified in Firebase from an earlier attempt —
    // the old flow verified it but could not tell our backend. With a session
    // back, this completes that handshake and no new email is needed.
    if (await authController.checkEmailVerification()) {
      // Keep the field in step with the just-confirmed address — without
      // this the "Email verified" checkmark's match against this text never
      // flips true, leaving "Verify Email" tappable forever and re-showing
      // this same success message on every subsequent tap.
      _emailController.text = authController.userEmail.value;
      if (mounted) setState(() {});
      RidenSnackbar.success(
        title: 'Email Verified',
        message: '$email is verified.',
      );
      return;
    }

    final sent = await authController.sendEmailVerificationLink(email);
    if (!sent || !mounted) return;
    Get.bottomSheet(
      EmailVerificationSheet(
        email: email,
        onVerified: () {
          if (mounted) setState(() {});
          Get.back();
        },
        onBack: () => Get.back(),
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  /// Tapping the email field opens a focused edit flow, like the phone field.
  /// Email changes are submitted for review; the saved address stays visible
  /// until the backend approves the request.
  Future<void> _openEmailChangeFlow() async {
    if (_isUpdatingEmail) return;
    final newEmailController = TextEditingController();
    var isSubmitting = false;

    try {
      await Get.bottomSheet(
        StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
            return Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(sheetContext).size.height * 0.6,
                ),
                child: Container(
                  padding: EdgeInsets.fromLTRB(24.w, 0, 24.w, 24.h),
                  decoration: BoxDecoration(
                    color: sheetContext.sheetBackground,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(30.r),
                      topRight: Radius.circular(30.r),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RidenDragHandle(
                        onDismiss: () => Navigator.maybePop(sheetContext),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(height: 8.h),
                              Text(
                                'Change Email',
                                style: AppTypography.h3(
                                  isDark ? Colors.white : Colors.black,
                                ),
                              ),
                              SizedBox(height: 6.h),
                              Text(
                                'Your new email will be sent for review. '
                                'You can verify it after it is approved.',
                                textAlign: TextAlign.center,
                                style: AppTypography.bodySmall(
                                  isDark ? Colors.white70 : Colors.black54,
                                ),
                              ),
                              SizedBox(height: 20.h),
                              CustomTextField(
                                label: 'New Email',
                                controller: newEmailController,
                                hintText: 'Enter your new email',
                                keyboardType: TextInputType.emailAddress,
                              ),
                              SizedBox(height: 20.h),
                              RidenPrimaryButton(
                                text: 'Submit Request',
                                isLoading: isSubmitting,
                                onTap: () async {
                                  final email = newEmailController.text.trim();
                                  if (email.isEmpty || !email.contains('@')) {
                                    RidenSnackbar.error(
                                      title: 'Invalid Email',
                                      message: 'Enter a valid email address.',
                                    );
                                    return;
                                  }
                                  if (email.toLowerCase() ==
                                      widget.email.trim().toLowerCase()) {
                                    RidenSnackbar.error(
                                      title: 'Email Unchanged',
                                      message:
                                          'Enter an email different from your current one.',
                                    );
                                    return;
                                  }

                                  setSheetState(() => isSubmitting = true);
                                  if (mounted) {
                                    setState(() => _isUpdatingEmail = true);
                                  }
                                  final authController =
                                      Get.find<AuthController>();
                                  final result = await authController
                                      .updateProfile(email: email);
                                  if (result.success) {
                                    await authController.fetchChangeRequests();
                                    if (!result.pending) {
                                      await authController.refreshProfile();
                                      if (mounted) {
                                        _emailController.text =
                                            authController.userEmail.value;
                                      }
                                    }
                                    if (mounted) {
                                      setState(() => _isUpdatingEmail = false);
                                    }
                                    if (sheetContext.mounted) {
                                      Navigator.maybePop(sheetContext);
                                    }
                                    return;
                                  }

                                  if (mounted) {
                                    setState(() => _isUpdatingEmail = false);
                                  }
                                  if (sheetContext.mounted) {
                                    setSheetState(() => isSubmitting = false);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
      );
    } finally {
      newEmailController.dispose();
    }
  }

  /// Finds the first pending change request touching any of [fields] —
  /// name is split into first_name/last_name server-side, so callers pass
  /// both to catch either half.
  Map<String, dynamic>? _pendingRequestForFields(
    AuthController authController,
    List<String> fields,
  ) {
    for (final req in authController.pendingChangeRequests) {
      final changes = (req['changes'] as List?) ?? [];
      final matches = changes.any(
        (c) => c is Map && fields.contains(c['field']),
      );
      if (matches) return req;
    }
    return null;
  }

  Widget _pendingBadge(String label, List<String> fields) {
    return Obx(() {
      final authController = Get.find<AuthController>();
      final req = _pendingRequestForFields(authController, fields);
      if (req == null) return const SizedBox.shrink();
      return Padding(
        padding: EdgeInsets.only(top: 6.h),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.hourglass_top_rounded,
              size: 14.sp,
              color: Colors.orange,
            ),
            SizedBox(width: 6.w),
            Text(
              '$label change pending review',
              style: AppTypography.label(Colors.orange),
            ),
            SizedBox(width: 10.w),
            GestureDetector(
              onTap: () async {
                final id = req['id'] as String?;
                if (id == null) return;
                final ok = await authController.cancelChangeRequest(id);
                if (ok) {
                  RidenSnackbar.success(
                    title: 'Cancelled',
                    message: 'Change request withdrawn.',
                  );
                }
              },
              child: Text(
                'Cancel',
                style: AppTypography.label(RidenColors.primaryBlue),
              ),
            ),
          ],
        ),
      );
    });
  }

  /// The latest change an admin turned down, with their note, so a rejected
  /// edit doesn't just look ignored. Hidden once the driver submits again or
  /// 14 days pass (AuthController.latestRejectedChangeRequest).
  Widget _rejectedNotice() {
    return Obx(() {
      final req = Get.find<AuthController>().rejectedChangeRequest.value;
      if (req == null) return const SizedBox.shrink();
      final note = req['review_note']?.toString().trim() ?? '';
      return Padding(
        padding: EdgeInsets.only(bottom: 14.h),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 16.sp, color: Colors.red),
            SizedBox(width: 6.w),
            Expanded(
              child: Text(
                note.isEmpty
                    ? 'Not approved: your last profile change was declined.'
                    : 'Not approved: $note',
                style: AppTypography.label(Colors.red),
              ),
            ),
          ],
        ),
      );
    });
  }

  Future<void> _pickImage() async {
    final ImagePicker picker = ImagePicker();
    // Use camera specifically as requested
    final XFile? image = await picker.pickImage(source: ImageSource.camera);

    if (image != null) {
      widget.onImageUpdated(image.path);
      // Local path shows instantly; the real photo goes to the backend.
      // A first photo applies at once; a change waits for admin review.
      Get.find<AuthController>().updateProfilePhoto(image.path);
    }
  }

  /// Tapping the (now read-only) phone field: collect the new number, then
  /// hand off to Firebase OTP verification before anything is submitted.
  Future<void> _openPhoneChangeFlow() async {
    final newPhoneController = TextEditingController();
    Country sheetCountry = _selectedCountry;
    await Get.bottomSheet(
      StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
          // Get.bottomSheet already resizes the modal route to avoid the
          // keyboard on its own — adding viewInsets.bottom padding here too
          // double-compensated and pushed the whole sheet to the top of the
          // screen. A max-height (matching EmailVerificationSheet's own
          // convention) plus a scroll view is enough: the sheet stays
          // anchored near the middle and only its content scrolls if the
          // keyboard leaves less room than that.
          return Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetContext).size.height * 0.6,
              ),
              child: Container(
                padding: EdgeInsets.fromLTRB(24.w, 0, 24.w, 24.h),
                decoration: BoxDecoration(
                  color: sheetContext.sheetBackground,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(30.r),
                    topRight: Radius.circular(30.r),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Pulled out as a sibling of the scroll view below
                    // (not inside it) — otherwise the scrollable content
                    // can capture the swipe before the handle's own
                    // gesture detector gets a clean shot at it.
                    RidenDragHandle(
                      onDismiss: () => Navigator.maybePop(sheetContext),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(height: 8.h),
                            Text(
                              'Change Phone Number',
                              style: AppTypography.h3(
                                isDark ? Colors.white : Colors.black,
                              ),
                            ),
                            SizedBox(height: 6.h),
                            Text(
                              "We'll text a verification code to the new number before it's saved.",
                              textAlign: TextAlign.center,
                              style: AppTypography.bodySmall(
                                isDark ? Colors.white70 : Colors.black54,
                              ),
                            ),
                            SizedBox(height: 20.h),
                            CustomTextField(
                              label: 'New Phone Number',
                              controller: newPhoneController,
                              hintText: 'Enter your new phone number',
                              keyboardType: TextInputType.phone,
                              prefixIcon: SizedBox(
                                width: 90,
                                child: Center(
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<Country>(
                                      value: sheetCountry,
                                      items: CountryService.countries.map((
                                        country,
                                      ) {
                                        return DropdownMenuItem<Country>(
                                          value: country,
                                          child: Text(
                                            '${country.flag} ${country.dialCode}',
                                            style: TextStyle(
                                              color: isDark
                                                  ? Colors.white
                                                  : Colors.black,
                                              fontSize: 13.sp,
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                      onChanged: (value) {
                                        if (value != null) {
                                          setSheetState(
                                            () => sheetCountry = value,
                                          );
                                        }
                                      },
                                      dropdownColor:
                                          sheetContext.sheetBackground,
                                      icon: const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(height: 20.h),
                            RidenPrimaryButton(
                              text: 'Send Code',
                              onTap: () async {
                                final raw = newPhoneController.text.trim();
                                if (raw.isEmpty) {
                                  RidenSnackbar.error(
                                    title: 'Error',
                                    message: 'Enter a phone number.',
                                  );
                                  return;
                                }
                                final e164 = raw.startsWith('+')
                                    ? raw
                                    : sheetCountry.toE164(raw);
                                final current = widget.phone.trim();
                                if (e164 == current) {
                                  RidenSnackbar.error(
                                    title: 'Error',
                                    message:
                                        'That matches your current phone number.',
                                  );
                                  return;
                                }
                                Navigator.maybePop(sheetContext);
                                await _startPhoneOtpVerification(e164);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  /// Sends the OTP and shows the existing verification screen (same one
  /// used at signup / re-auth — already has its own working back button).
  /// Only on a verified code does this submit the change, so nothing is
  /// saved before the driver actually proves they own the new number.
  Future<void> _startPhoneOtpVerification(String e164Phone) async {
    // The new number is attached to the driver's existing Firebase user
    // (updatePhoneNumber), so that user must be signed in first.
    if (!await _ensureFirebaseSession() || !mounted) return;
    RidenSnackbar.warning(
      title: 'Verify New Number',
      message: 'Enter the code we just sent to $e164Phone to continue.',
    );
    await Get.to(
      () => SignupOtpScreen(
        phoneNumber: e164Phone,
        // Update the signed-in Firebase user's phone; signing in with the new
        // number's credential would switch to a different Firebase user.
        updateExistingPhone: true,
        onVerified: () {
          Get.back(); // close the OTP screen, back to Account Details
          unawaited(_applyVerifiedPhoneChange(e164Phone));
        },
      ),
    );
  }

  /// The number is Firebase-verified at this point; submit it to the
  /// profile endpoint along with a fresh Firebase ID token proving that
  /// verification, so the backend can apply the phone change immediately
  /// instead of gating it like name/email — falls back to the existing
  /// "pending review" behavior if the token can't be obtained or the
  /// backend doesn't recognize it.
  Future<void> _applyVerifiedPhoneChange(String e164Phone) async {
    if (!mounted) return;
    setState(() => _isUpdatingPhone = true);
    final authController = Get.find<AuthController>();
    String? verificationToken;
    try {
      verificationToken = await FirebaseAuth.instance.currentUser?.getIdToken(
        true,
      );
    } catch (_) {
      // No token available — updateProfile() falls back to today's
      // admin-approval flow for the phone field.
    }
    final result = await authController.updateProfile(
      phone: e164Phone,
      phoneVerificationToken: verificationToken,
    );
    await authController.fetchChangeRequests();
    if (result.success) await authController.refreshProfile();
    if (!mounted) return;
    setState(() {
      _isUpdatingPhone = false;
      if (result.success && !result.pending) {
        _phoneController.text = authController.userPhone.value;
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _genderController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30.h,
          left: 0,
          right: 0,
          child: SafeArea(child: RidenTopBar(onBack: widget.onBackPressed)),
        ),

        // Standardized Responsive Sheet Overlay
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(
                  radius: 30,
                  onlyTop: true,
                  lightMode: Theme.of(context).brightness != Brightness.dark,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(onDismiss: widget.onHomePressed),

                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // "Account" Title
                            Center(
                              child: Text(
                                "Account",
                                style: AppTypography.h2(context.textPrimary),
                              ),
                            ),

                            SizedBox(height: 24.h),

                            // Profile Image with Edit Icon
                            Center(
                              child: Stack(
                                children: [
                                  const DriverAvatar(
                                    radius: 40,
                                    borderColor: RidenColors.accentCyan,
                                    borderWidth: 2,
                                  ),
                                  Positioned(
                                    bottom: 0,
                                    right: 0,
                                    child: GestureDetector(
                                      onTap: _pickImage,
                                      child: Container(
                                        padding: EdgeInsets.all(4.r),
                                        decoration: BoxDecoration(
                                          color: RidenColors.primaryBlue,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          Icons.camera_alt_rounded,
                                          color:
                                              Theme.of(context).brightness ==
                                                  Brightness.dark
                                              ? Colors.white
                                              : Colors.black,
                                          size: 18.sp,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            SizedBox(height: 22.h),

                            _rejectedNotice(),

                            // Full Name — not directly editable; a name
                            // change goes through Support instead.
                            CustomTextField(
                              label: "Full Name",
                              controller: _nameController,
                              hintText: "Enter your full name",
                              readOnly: true,
                              suffixIcon: TextButton(
                                onPressed: widget.onRequestNameChange,
                                child: Text(
                                  'Support',
                                  style: AppTypography.label(
                                    RidenColors.primaryBlue,
                                  ),
                                ),
                              ),
                            ),
                            _pendingBadge('Name', ['first_name', 'last_name']),

                            SizedBox(height: 20.h),

                            // Email
                            CustomTextField(
                              label: "Email",
                              controller: _emailController,
                              hintText: "Enter your email",
                              keyboardType: TextInputType.emailAddress,
                              readOnly: true,
                              onTap: _isUpdatingEmail
                                  ? null
                                  : _openEmailChangeFlow,
                              suffixIcon: _isUpdatingEmail
                                  ? Padding(
                                      padding: EdgeInsets.all(12.r),
                                      child: SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: RidenColors.primaryBlue,
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      Icons.edit_outlined,
                                      size: 18.sp,
                                      color: RidenColors.primaryBlue,
                                    ),
                            ),
                            SizedBox(height: 8.h),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Obx(() {
                                final authController =
                                    Get.find<AuthController>();
                                final typed = _emailController.text
                                    .trim()
                                    .toLowerCase();
                                final profileEmail = authController
                                    .userEmail
                                    .value
                                    .trim()
                                    .toLowerCase();
                                final confirmed = authController
                                    .verifiedEmail
                                    .value
                                    .trim()
                                    .toLowerCase();
                                final verified =
                                    authController.isEmailVerifiedFor(typed);
                                if (verified) {
                                  return Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.check_circle,
                                        size: 16.sp,
                                        color: Colors.green,
                                      ),
                                      SizedBox(width: 6.w),
                                      Text(
                                        'Email verified',
                                        style: AppTypography.label(
                                          Colors.green,
                                        ),
                                      ),
                                    ],
                                  );
                                }
                                if (typed != profileEmail &&
                                    typed != confirmed) {
                                  return Text(
                                    'Update profile to verify new email',
                                    style: AppTypography.label(Colors.orange),
                                  );
                                }

                                return GestureDetector(
                                  onTap: _startEmailVerification,
                                  child: Text(
                                    'Verify Email',
                                    style: AppTypography.label(
                                      RidenColors.primaryBlue,
                                    ),
                                  ),
                                );
                              }),
                            ),
                            _pendingBadge('Email', ['email']),

                            SizedBox(height: 20.h),

                            // Phone Number — tap to change: sends an OTP to
                            // the new number and verifies it before anything
                            // is submitted (see _openPhoneChangeFlow).
                            CustomTextField(
                              label: "Phone Number",
                              controller: _phoneController,
                              hintText: "Enter your phone number",
                              keyboardType: TextInputType.phone,
                              readOnly: true,
                              onTap: _isUpdatingPhone
                                  ? null
                                  : _openPhoneChangeFlow,
                              suffixIcon: _isUpdatingPhone
                                  ? Padding(
                                      padding: EdgeInsets.all(12.r),
                                      child: SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: RidenColors.primaryBlue,
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      Icons.edit_outlined,
                                      size: 18.sp,
                                      color: RidenColors.primaryBlue,
                                    ),
                            ),
                            _pendingBadge('Phone', ['phone']),

                            SizedBox(height: 20.h),

                            // Gender is set during signup and is read-only here.
                            CustomTextField(
                              label: "Gender",
                              controller: _genderController,
                              hintText: "Not provided at sign-up",
                              readOnly: true,
                            ),
                            _pendingBadge('Gender', ['gender']),

                            // Licence number: read-only, set by the server
                            // once the licence is approved (hidden before).
                            Obx(
                              () => LicenceNumberField(
                                licenceNumber: Get.find<AuthController>()
                                    .userLicenceNumber
                                    .value,
                              ),
                            ),

                            SizedBox(height: 22.h),
                          ],
                        ),
                      ),
                    ),

                    // Fixed Bottom Section
                    /* PersistentBottomSection(
                      onHomePressed: widget.onHomePressed,
                      onMenuPressed: widget.onMenuPressed,
                      onActionPressed: widget.onActionPressed,
                      actionText: 'You are online now',
                      isMenuActive: true,
                    ), */
                  ],
                ),
              ),
            )),
          ),
        ),
      ],
    );
  }
}
