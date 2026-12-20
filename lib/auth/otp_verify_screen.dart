import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

class OtpVerifyScreen extends StatefulWidget {
  final String phoneNumber;
  const OtpVerifyScreen({super.key, required this.phoneNumber});

  @override
  State<OtpVerifyScreen> createState() => _OtpVerifyScreenState();
}

class _OtpVerifyScreenState extends State<OtpVerifyScreen> {
  // Firebase OTP requires 6 digits
  final List<TextEditingController> _controllers = List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());
  final authController = Get.find<AuthController>();

  @override
  void dispose() {
    for (var controller in _controllers) {
      controller.dispose();
    }
    for (var node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _onChanged(String value, int index) {
    setState(() {});
    if (value.isNotEmpty && index < 5) {
      _focusNodes[index + 1].requestFocus();
    } else if (value.isEmpty && index > 0) {
      _focusNodes[index - 1].requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BackgroundImage(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24.w),
            child: Column(
              children: [
                SizedBox(height: 20.h),
                Row(
                  children: [
                    GestureDetector(
                      key: const Key('otp-verify-back'),
                      onTap: () => Navigator.of(context).maybePop(),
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
                  'Verification Code',
                  style: AppTypography.h1(
                      Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
                ),
                SizedBox(height: 12.h),
                Text(
                  'Code has been sent to ${widget.phoneNumber}',
                  style: AppTypography.bodyMedium(
                      Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 24.h),
                // OTP Fields (6 for Firebase)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(6, (index) {
                    return SizedBox(
                      width: 45.w,
                      height: 55.h,
                      child: TextField(
                        controller: _controllers[index],
                        focusNode: _focusNodes[index],
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        maxLength: 1,
                        onChanged: (value) => _onChanged(value, index),
                        style: AppTypography.priceLarge(
                          _controllers[index].text.isNotEmpty
                              ? const Color(0xFF4A54E5)
                              : (Theme.of(context).brightness == Brightness.dark
                                  ? Colors.white
                                  : Colors.black87),
                        ),
                        decoration: InputDecoration(
                          counterText: '',
                          filled: true,
                          fillColor: _controllers[index].text.isNotEmpty
                              ? const Color(0xFFB2CDFF)
                              : (Theme.of(context).brightness == Brightness.dark
                                  ? Colors.white.withValues(alpha: 0.1)
                                  : const Color(0xFFE8EEFF)),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10.r),
                            borderSide: BorderSide(
                              color: Theme.of(context).brightness == Brightness.dark
                                  ? Colors.white24
                                  : const Color(0xFFB0C4F8),
                              width: 1.2,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10.r),
                            borderSide: BorderSide(
                              color: Theme.of(context).brightness == Brightness.dark
                                  ? Colors.white24
                                  : const Color(0xFFB0C4F8),
                              width: 1.2,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10.r),
                            borderSide: const BorderSide(
                              color: Color(0xFF4A54E5),
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                SizedBox(height: 24.h),
                Obx(() => CustomButton(
                  text: authController.isLoading.value ? 'Verifying...' : 'Verify Code',
                  isBlue: true,
                  onPressed: () async {
                    String otp = _controllers.map((c) => c.text).join();
                    if (otp.isNotEmpty) {
                      final credential = await authController.verifyOTP(otp, purpose: 'login');
                      if (credential != null) {
                        goAfterSignIn();
                      }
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

