import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/auth/reset_password_screen.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _identifierController = TextEditingController();
  final authController = Get.find<AuthController>();

  @override
  Widget build(BuildContext context) {
    return BackgroundImage(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24.w),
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
                Spacer(flex: 1),
                Text(
                  'Forgot Password',
                  style: AppTypography.h1(
                    Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                  ),
                ),
                SizedBox(height: 12.h),
                Text(
                  'Enter your email or phone number. We will send you an OTP to reset your password.',
                  style: AppTypography.bodyMedium(
                    Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
                  ),
                ),
                SizedBox(height: 24.h),
                CustomTextField(
                  label: 'Email or Phone Number',
                  hintText: 'Enter your email or phone',
                  controller: _identifierController,
                ),
                SizedBox(height: 24.h),
                Obx(() => CustomButton(
                  text: authController.isLoading.value ? 'Sending...' : 'Send OTP',
                  isBlue: true,
                  onPressed: () async {
                    if (_identifierController.text.isNotEmpty) {
                      bool success = await authController.forgotPassword(_identifierController.text.trim());
                      if (success) {
                        Get.to(() => ResetPasswordScreen(identifier: _identifierController.text.trim()));
                      }
                    } else {
                      RidenSnackbar.error(title: 'Error', message: 'Please enter your email or phone number');
                    }
                  },
                )),
                Spacer(flex: 3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
