import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';

/// Shown once, right after sign-in, when the driver's profile has no usable
/// name yet — a fresh Apple/Google grant with no name, Apple's one-time name
/// never captured on this device, or any other path that left
/// [AuthController]'s first/last name empty (or the 'Driver' placeholder
/// used when nothing was known at all; see signInWithApple/signInWithGoogle).
///
/// [goAfterSignIn] (post_sign_in.dart) checks that same condition and pushes
/// this before its own routing — this screen never navigates anywhere
/// itself, so there is exactly one landing navigation, not two.
class ConfirmNameScreen extends StatefulWidget {
  const ConfirmNameScreen({super.key});

  @override
  State<ConfirmNameScreen> createState() => _ConfirmNameScreenState();
}

class _ConfirmNameScreenState extends State<ConfirmNameScreen> {
  final _authController = Get.find<AuthController>();
  late final TextEditingController _firstNameController;
  late final TextEditingController _lastNameController;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _firstNameController = TextEditingController(
      text: _usable(_authController.userFirstName.value),
    );
    _lastNameController = TextEditingController(
      text: _usable(_authController.userLastName.value),
    );
  }

  /// [v] with the 'Driver' no-name placeholder treated as blank, so it is
  /// never offered back to the driver as if it were their real name.
  String _usable(String v) {
    final trimmed = v.trim();
    return trimmed == 'Driver' ? '' : trimmed;
  }

  Future<bool> _validateFields() async {
    if (_firstNameController.text.trim().isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Please enter your first name',
      );
      return false;
    }
    if (_lastNameController.text.trim().isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Please enter your last name',
      );
      return false;
    }
    return true;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final result = await _authController.updateProfile(
      firstName: _firstNameController.text.trim(),
      lastName: _lastNameController.text.trim(),
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    // A failure already showed its own snackbar inside updateProfile(); stay
    // on screen so the driver can retry rather than moving on unconfirmed.
    if (result.success) Get.back();
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return PopScope(
      // No skipping this with a back gesture / system back button — only
      // the Continue button's own successful save (Get.back() above, a
      // direct pop) dismisses it.
      canPop: false,
      child: BackgroundImage(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 24.w),
              child: Column(
                children: [
                  SizedBox(height: 40.h),
                  Text(
                    'RIDEN',
                    style: GoogleFonts.audiowide(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.2)
                          : AppColors.primaryBlue.withValues(alpha: 0.3),
                      fontSize: 40.sp,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 2,
                    ),
                  ),
                  SizedBox(height: 24.h),
                  Text(
                    'Confirm Your Name',
                    style: AppTypography.h1(isDark ? Colors.white : Colors.black),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 10.h),
                  Text(
                    'Please confirm your name is correct — riders will see this.',
                    style: AppTypography.bodyMedium(
                      isDark ? Colors.white70 : Colors.black87,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 28.h),
                  CustomTextField(
                    key: const Key('confirm-name-first'),
                    label: 'First Name',
                    hintText: 'Enter Your First Name',
                    controller: _firstNameController,
                  ),
                  SizedBox(height: 16.h),
                  CustomTextField(
                    key: const Key('confirm-name-last'),
                    label: 'Last Name',
                    hintText: 'Enter Your Last Name',
                    controller: _lastNameController,
                  ),
                  SizedBox(height: 32.h),
                  CustomButton(
                    key: const Key('confirm-name-continue'),
                    text: _submitting ? 'Saving...' : 'Continue',
                    isBlue: true,
                    validateFields: _validateFields,
                    onPressed: () {
                      if (!_submitting) _submit();
                    },
                  ),
                  SizedBox(height: 24.h),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
