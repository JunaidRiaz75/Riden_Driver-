import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';
import 'package:riden_driver_app/auth/device_check_screen.dart';
import 'package:riden_driver_app/auth/sign_up_prefill.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/services/country_service.dart';

class PhoneLoginScreen extends StatefulWidget {
  const PhoneLoginScreen({super.key});

  @override
  State<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends State<PhoneLoginScreen> {
  final _phoneController = TextEditingController();
  final authController = Get.find<AuthController>();
  Country _selectedCountry = CountryService.fallback;

  @override
  void initState() {
    super.initState();
    // Default the dial code to the user's local country.
    CountryService.detect().then((country) {
      if (mounted) setState(() => _selectedCountry = country);
    });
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
                        child: Icon(
                          Icons.arrow_back,
                          color: Colors.black,
                          size: 20.sp,
                        ),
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
                  'Enter Phone Number',
                  style: AppTypography.h1(
                    Theme.of(context).brightness == Brightness.dark
                        ? Colors.white
                        : Colors.black,
                  ),
                ),
                SizedBox(height: 12.h),
                Text(
                  'We will send you a 6-digit verification code.',
                  style: AppTypography.bodyMedium(
                    Theme.of(context).brightness == Brightness.dark
                        ? Colors.white70
                        : Colors.black87,
                  ),
                ),
                SizedBox(height: 24.h),
                CustomTextField(
                  label: 'Phone Number',
                  hintText: 'Enter your phone number',
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  prefixIcon: SizedBox(
                    width: 90,
                    child: Center(
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<Country>(
                          value: _selectedCountry,
                          items: CountryService.countries.map((country) {
                            return DropdownMenuItem<Country>(
                              value: country,
                              child: Text(
                                '${country.flag} ${country.dialCode}',
                                style: TextStyle(
                                  color:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white
                                      : Colors.black,
                                  fontSize: 13.sp,
                                ),
                              ),
                            );
                          }).toList(),
                          onChanged: (value) => setState(() {
                            if (value != null) _selectedCountry = value;
                          }),
                          dropdownColor: context.sheetBackground,
                          icon: const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 24.h),
                Obx(
                  () => CustomButton(
                    text: authController.isLoading.value
                        ? 'Sending...'
                        : 'Send Code',
                    isBlue: true,
                    onPressed: () async {
                      if (_phoneController.text.isEmpty) return;
                      final fullNumber = _selectedCountry.toE164(
                        _phoneController.text,
                      );
                      // Gate check: does an account exist for this phone? (/otp/send
                      // itself sends nothing — Firebase's own SMS send is next.)
                      final exists = await authController.sendOtp(
                        fullNumber,
                        purpose: 'login',
                      );
                      if (!exists) {
                        // No account for this number: sign-up with it (and
                        // its country) filled in, instead of an error.
                        openSignUpIfNoAccount(
                          replace: true,
                          prefill: SignUpPrefill(
                            phoneNational: _phoneController.text
                                .replaceAll(RegExp(r'[^0-9]'), '')
                                .replaceFirst(RegExp(r'^0+'), ''),
                            country: _selectedCountry,
                            typed: fullNumber,
                          ),
                        );
                        return;
                      }
                      Get.to(
                        () => DeviceCheckScreen(
                          accountPhone: fullNumber,
                          emailAddress:
                              authController.lastPhoneLoginEmail.isNotEmpty
                              ? authController.lastPhoneLoginEmail
                              : authController.userEmail.value,
                          recoveryToken:
                              authController.lastPhoneLoginRecoveryToken,
                          onPhoneVerified:
                              authController.completePhoneLoginWithFirebase,
                          onSignedIn: goAfterSignIn,
                        ),
                      );
                    },
                  ),
                ),
                Spacer(flex: 3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
