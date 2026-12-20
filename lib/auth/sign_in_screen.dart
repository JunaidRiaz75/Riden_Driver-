// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:riden_driver_app/auth/sign_up_screen.dart';
import 'package:riden_driver_app/auth/phone_login_screen.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';
import 'package:riden_driver_app/auth/forgot_password_screen.dart';
import 'package:riden_driver_app/auth/account_recovery_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  /// Flip to true once the recovery flow is ready to be reachable straight
  /// from sign in; until then the device-check MFA screen is the only entry
  /// point.
  static const _accountRecoveryLinkEnabled = false;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  late AuthController authController;

  /// How the typed email's account signs in when it has no password
  /// (`google`, `apple`, or `phone_otp` when it has neither): the form hides
  /// the password field and points at these buttons instead. Empty shows the
  /// normal form — also while the answer is unknown, so a slow or failed
  /// lookup never blocks a sign-in.
  Set<String> _passwordlessMethods = {};
  Timer? _methodsTimer;
  String _identifier = '';
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$');

  @override
  void initState() {
    super.initState();
    debugLog('✅ SignInScreen initState called');
    authController = Get.find<AuthController>();
    debugLog('✅ AuthController initialized');
  }

  @override
  Widget build(BuildContext context) {
    debugLog('🔵 SignInScreen build called');
    return BackgroundImage(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            // Header

            SafeArea(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  SizedBox(height: 20.h), // Space for header
                  // Input Fields
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24.w),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Column(
                            children: [
                              Text(
                                'RIDEN',
                                style: GoogleFonts.audiowide(
                                  color:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white.withOpacity(0.2)
                                      : AppColors.primaryBlue.withOpacity(0.3),
                                  fontSize: 40.sp,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: 2,
                                ),
                              ),
                              SizedBox(height: 46.h),
                            ],
                          ),
                        ),
                        CustomTextField(
                          label: 'Email or Phone Number',
                          hintText: 'Enter your email/phone here',
                          controller: _emailController,
                          textAlign: TextAlign.center,
                          onChanged: _onIdentifierChanged,
                        ),
                        SizedBox(height: 16.h),
                        if (_passwordlessMethods.isNotEmpty) ...[
                          _passwordlessNote(context),
                          SizedBox(height: 16.h),
                        ],
                        if (_passwordlessMethods.isEmpty) ...[
                          CustomTextField(
                            label: 'Password',
                            hintText: 'Enter your password',
                            controller: _passwordController,
                            obscureText: _obscurePassword,
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                color:
                                    Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? Colors.white54
                                    : AppColors.textLight,
                                size: 20.sp,
                              ),
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                            ),
                          ),
                          SizedBox(height: 8.h),
                          Align(
                            alignment: Alignment.centerRight,
                            child: GestureDetector(
                              onTap: () =>
                                  Get.to(() => const ForgotPasswordScreen()),
                              child: Text(
                                'Forgot Password?',
                                style: AppTypography.bodyMedium(
                                  Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white
                                      : AppColors.primaryBlue,
                                ),
                              ),
                            ),
                          ),
                        ],
                        // Hidden for now — account recovery stays reachable
                        // only from the device-check MFA screen until this
                        // entry point is ready to launch from sign in too.
                        if (_accountRecoveryLinkEnabled) ...[
                          SizedBox(height: 8.h),
                          Align(
                            alignment: Alignment.centerRight,
                            child: GestureDetector(
                              key: const Key('account-recovery-link'),
                              onTap: () =>
                                  Get.to(() => const AccountRecoveryScreen()),
                              child: Text(
                                "Can't access your phone or email?",
                                style: AppTypography.bodySmall(
                                  Theme.of(context).brightness == Brightness.dark
                                      ? Colors.white70
                                      : AppColors.textLight,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: 24.h),
                  // Sign In Button
                  if (_passwordlessMethods.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24.w),
                      child: Obx(
                        () => CustomButton(
                          text: authController.isLoading.value
                              ? 'Signing In...'
                              : 'Sign In',
                          isBlue: true,
                          validateFields: _validateFields,
                          onPressed: () {
                            if (!authController.isLoading.value) {
                              _handleLogin();
                            }
                          },
                        ),
                      ),
                    ),
                  SizedBox(height: 24.h),
                  // Divider
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24.w),
                    child: Row(
                      children: [
                        Expanded(
                          child: Divider(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? Colors.white.withOpacity(0.3)
                                : AppColors.lightBorder,
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 16.w),
                          child: Text(
                            'or',
                            style: AppTypography.bodyMedium(
                              Theme.of(context).brightness == Brightness.dark
                                  ? Colors.white
                                  : AppColors.textDark,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Divider(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? Colors.white.withOpacity(0.3)
                                : AppColors.lightBorder,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 24.h),
                  // Social Buttons
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24.w),
                    child: Column(
                      children: [
                        _highlighted(
                          'google',
                          CustomButton(
                            text: 'Continue with Google',
                            isDark: false,
                            hasBorder: false,
                            icon: Image.asset(
                              'assets/images/google.png',
                              width: 20,
                            ),
                            onPressed: () async {
                              final credential = await authController
                                  .signInWithGoogle();
                              if (credential != null) {
                                goAfterSignIn();
                              } else {
                                openDeviceCheckIfPending();
                              }
                            },
                          ),
                        ),
                        SizedBox(height: 12.h),
                        _highlighted(
                          'apple',
                          CustomButton(
                            text: 'Continue with Apple',
                            isDark: false,
                            hasBorder: false,
                            icon: Image.asset(
                              'assets/images/apple.png',
                              width: 22,
                            ),
                            onPressed: () async {
                              final credential = await authController
                                  .signInWithApple();
                              if (credential != null) {
                                goAfterSignIn();
                              } else {
                                openDeviceCheckIfPending();
                              }
                            },
                          ),
                        ),
                        SizedBox(height: 12.h),
                        _highlighted(
                          'phone_otp',
                          CustomButton(
                            text: 'Continue with Phone',
                            isDark: false,
                            hasBorder: false,
                            icon: Image.asset(
                              'assets/images/phone.png',
                              width: 20,
                            ),
                            onPressed: () =>
                                Get.to(() => const PhoneLoginScreen()),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 24.h),
                  // Footer
                  Center(
                    child: RichText(
                      text: TextSpan(
                        text: "Don't have an account? ",
                        style: AppTypography.bodyMedium(
                          Theme.of(context).brightness == Brightness.dark
                              ? Colors.white
                              : AppColors.textDark,
                        ),
                        children: [
                          TextSpan(
                            text: 'Sign Up',
                            recognizer: TapGestureRecognizer()
                              ..onTap = () =>
                                  Get.to(() => const SignupScreen()),
                            style: GoogleFonts.poppins(
                              color:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? const Color(0xFF7B8CFF)
                                  : AppColors.primaryBlue,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 30.h),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleLogin() async {
    if (authController.isLoading.value) return; // no double sign-up push
    if (await _validateFields()) {
      bool success = await authController.login(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );

      if (success) {
        goAfterSignIn();
      } else if (!openSignUpIfNoAccount()) {
        // No account for what was typed went to sign-up above (no error).
        // Unrecognized-device / account-takeover guard: verify the challenge.
        openDeviceCheckIfPending();
      }
    }
  }

  /// The typed email/phone field changed: once it's a complete email and
  /// typing pauses, ask the server how that account signs in. Not called for
  /// a phone number or an incomplete email — there's nothing to look up yet.
  void _onIdentifierChanged(String text) {
    final identifier = text.trim();
    if (identifier == _identifier) return;
    _identifier = identifier;
    _methodsTimer?.cancel();
    if (_passwordlessMethods.isNotEmpty) {
      setState(() => _passwordlessMethods = {});
    }
    if (!_emailPattern.hasMatch(identifier)) return;
    _methodsTimer = Timer(
      const Duration(milliseconds: 600),
      () => _lookUpLoginMethods(identifier),
    );
  }

  Future<void> _lookUpLoginMethods(String email) async {
    final methods = await authController.loginMethods(email);
    // Edited or left meanwhile: this answer is about another email.
    if (!mounted || email != _identifier) return;
    if (methods.contains('password')) return;
    final social = [
      if (methods.contains('google')) 'google',
      if (methods.contains('apple')) 'apple',
    ];
    setState(() {
      _passwordlessMethods = social.isNotEmpty
          ? social.toSet()
          : {if (methods.contains('phone_otp')) 'phone_otp'};
    });
  }

  Widget _passwordlessNote(BuildContext context) {
    const names = {'google': 'Google', 'apple': 'Apple', 'phone_otp': 'Phone'};
    final ways = _passwordlessMethods
        .map((m) => 'Continue with ${names[m]}')
        .join(' or ');
    return Text(
      'This account has no password. Use $ways to sign in.',
      key: const Key('sign-in-passwordless-note'),
      textAlign: TextAlign.center,
      style: AppTypography.bodyMedium(
        Theme.of(context).brightness == Brightness.dark
            ? Colors.white
            : AppColors.textDark,
      ),
    );
  }

  /// Rings the button that signs in the typed email's account.
  Widget _highlighted(String method, Widget button) {
    final on = _passwordlessMethods.contains(method);
    return Container(
      key: on ? Key('sign-in-highlight-$method') : null,
      padding: EdgeInsets.all(on ? 3 : 0),
      decoration: on
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(19.r),
              border: Border.all(color: AppColors.primaryBlue, width: 2),
            )
          : null,
      child: button,
    );
  }

  /// Validate fields and return true if valid
  Future<bool> _validateFields() async {
    if (_emailController.text.isEmpty) {
      RidenSnackbar.error(title: 'Error', message: 'Please enter your email');
      return false;
    }
    if (_passwordController.text.isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Please enter your password',
      );
      return false;
    }
    return true;
  }

  @override
  void dispose() {
    _methodsTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }
}
