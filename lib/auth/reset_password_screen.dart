import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/auth/sign_in_screen.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

class ResetPasswordScreen extends StatefulWidget {
  final String identifier;
  const ResetPasswordScreen({super.key, required this.identifier});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _otpController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  final authController = Get.find<AuthController>();

  @override
  Widget build(BuildContext context) {
    return BackgroundImage(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24.w),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: 20.h),
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () => Get.back(),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.arrow_back, color: Colors.black, size: 20.sp),
                        ),
                      ),
                      SizedBox(width: 65.w),
                      Text(
                        'RIDEN',
                        style: GoogleFonts.audiowide(
                          fontSize: 40.sp,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 2,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.white.withValues(alpha: 0.2)
                              : AppColors.primaryBlue.withValues(alpha: 0.3),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 40.h),
                  Text(
                    'Reset Password',
                    style: AppTypography.h1(
                      Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                    ),
                  ),
                  SizedBox(height: 12.h),
                  Text(
                    'Enter the OTP sent to ${widget.identifier} and your new password.',
                    style: AppTypography.bodyMedium(
                      Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  SizedBox(height: 24.h),
                  CustomTextField(
                    label: 'OTP',
                    hintText: 'Enter OTP',
                    controller: _otpController,
                    keyboardType: TextInputType.number,
                  ),
                  SizedBox(height: 16.h),
                  CustomTextField(
                    label: 'New Password',
                    hintText: 'Enter new password',
                    controller: _newPasswordController,
                    obscureText: _obscurePassword,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        color: Theme.of(context).brightness == Brightness.dark ? Colors.white54 : AppColors.textLight,
                        size: 20.sp,
                      ),
                      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                  SizedBox(height: 16.h),
                  CustomTextField(
                    label: 'Confirm New Password',
                    hintText: 'Confirm new password',
                    controller: _confirmPasswordController,
                    obscureText: _obscureConfirmPassword,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureConfirmPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        color: Theme.of(context).brightness == Brightness.dark ? Colors.white54 : AppColors.textLight,
                        size: 20.sp,
                      ),
                      onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
                    ),
                  ),
                  SizedBox(height: 24.h),
                  Obx(() => CustomButton(
                    text: authController.isLoading.value ? 'Resetting...' : 'Reset Password',
                    isBlue: true,
                    onPressed: () async {
                      if (_otpController.text.isEmpty || _newPasswordController.text.isEmpty) {
                        RidenSnackbar.error(title: 'Error', message: 'Please fill all fields');
                        return;
                      }
                      if (_newPasswordController.text != _confirmPasswordController.text) {
                        RidenSnackbar.error(title: 'Error', message: 'Passwords do not match');
                        return;
                      }
                      bool success = await authController.resetPassword(
                        widget.identifier,
                        _otpController.text.trim(),
                        _newPasswordController.text.trim(),
                      );
                      if (success) {
                        Get.offAll(() => const SignInScreen());
                      }
                    },
                  )),
                  SizedBox(height: 40.h),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
