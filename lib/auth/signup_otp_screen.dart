import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/Registration/compliance_screen.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// OTP verification screen shown after Sign Up.
/// Uses Firebase Phone Auth to verify the driver's phone number
/// before allowing them to proceed to the Compliance screen.
class SignupOtpScreen extends StatefulWidget {
  final String phoneNumber;

  /// When supplied, the screen is being reused to RE-AUTHENTICATE an existing
  /// driver (e.g. Firebase revoked the session after an email change) rather
  /// than to finish signup — so it hands control back instead of sending the
  /// driver into the registration flow.
  final VoidCallback? onVerified;
  final bool updateExistingPhone;

  /// Shown instead of [phoneNumber] under "A 6-digit code was sent to"
  /// (the new-device check shows the account number masked).
  final String? displayNumber;

  const SignupOtpScreen({
    super.key,
    required this.phoneNumber,
    this.onVerified,
    this.updateExistingPhone = false,
    this.displayNumber,
  });

  @override
  State<SignupOtpScreen> createState() => _SignupOtpScreenState();
}

class _SignupOtpScreenState extends State<SignupOtpScreen>
    with TickerProviderStateMixin {
  final List<TextEditingController> _controllers =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());
  final authController = Get.find<AuthController>();

  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;

  // Resend cooldown
  int _resendSeconds = 60;
  bool _canResend = false;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _shakeAnimation = Tween<double>(begin: 0, end: 12).animate(
      CurvedAnimation(parent: _shakeController, curve: Curves.elasticIn),
    );

    // Start countdown
    _startResendTimer();

    // Trigger Firebase OTP send
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sendFirebaseOtp();
    });
  }

  void _startResendTimer() {
    _resendSeconds = 60;
    _canResend = false;
    Future.doWhile(() async {
      await Future.delayed(const Duration(seconds: 1));
      if (!mounted) return false;
      setState(() {
        if (_resendSeconds > 0) {
          _resendSeconds--;
        } else {
          _canResend = true;
        }
      });
      return _resendSeconds > 0;
    });
  }

  Future<void> _sendFirebaseOtp() async {
    if (widget.updateExistingPhone) {
      await authController.sendPhoneUpdateOtp(
        widget.phoneNumber,
        onAutoVerified: () {
          if (!mounted) return;
          _dismissKeyboard();
          widget.onVerified?.call();
        },
      );
      return;
    }

    // Firebase sends the SMS directly (no backend SMS provider needed).
    // If Android auto-retrieves the code, proceed straight to Compliance.
    await authController.sendFirebaseOtp(
      widget.phoneNumber,
      onAutoVerified: () {
        if (!mounted) return;
        _dismissKeyboard();
        // Reused for re-authentication / the sign-in step-up: hand back
        // instead of starting the registration flow.
        if (widget.onVerified != null) {
          widget.onVerified!();
        } else {
          Get.offAll(() => const ComplianceScreen());
        }
      },
    );
  }

  @override
  void dispose() {
    _shakeController.dispose();
    for (var c in _controllers) {
      c.dispose();
    }
    for (var n in _focusNodes) {
      n.dispose();
    }
    super.dispose();
  }

  /// The code boxes use a number pad, which on iOS has no return key to
  /// resign through — without this, it stays open over whatever screen
  /// comes next once verification succeeds.
  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
  }

  void _onChanged(String value, int index) {
    setState(() {});
    if (value.isNotEmpty && index < 5) {
      _focusNodes[index + 1].requestFocus();
    } else if (value.isEmpty && index > 0) {
      _focusNodes[index - 1].requestFocus();
    }
  }

  Future<void> _verifyOtp() async {
    final otp = _controllers.map((c) => c.text).join();
    if (otp.length < 6) {
      RidenSnackbar.error(
          title: 'Error', message: 'Please enter the full 6-digit code');
      _shakeController.forward(from: 0);
      return;
    }

    // Phone changes update the existing Firebase user rather than signing in
    // as a different account. Signup/re-auth keeps its existing behavior.
    final success = widget.updateExistingPhone
        ? await authController.confirmPhoneUpdateOtp(otp)
        : await authController.confirmFirebaseOtp(otp);
    if (success) {
      _dismissKeyboard();
      if (widget.onVerified != null) {
        widget.onVerified!();
        return;
      }
      // Phone verified and registration complete — proceed to Compliance
      Get.offAll(() => const ComplianceScreen());
    } else {
      _shakeController.forward(from: 0);
      // Clear all fields on failure
      for (var c in _controllers) {
        c.clear();
      }
      _focusNodes[0].requestFocus();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return BackgroundImage(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24.w),
            child: Column(
              children: [
                SizedBox(height: 20.h),

                // ── Header row ──────────────────────────────────────────────
                Row(
                  children: [
                    GestureDetector(
                      key: const Key('signup-otp-back'),
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.arrow_back,
                            color: Colors.black, size: 20.sp),
                      ),
                    ),
                    SizedBox(width: 65.w),
                    Text(
                      'RIDEN',
                      style: GoogleFonts.audiowide(
                        fontSize: 40.sp,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 2,
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.2)
                            : AppColors.primaryBlue.withValues(alpha: 0.3),
                      ),
                    ),
                  ],
                ),

                const Spacer(flex: 1),

                // ── Title ───────────────────────────────────────────────────
                Text(
                  'Verify Your Number',
                  style: AppTypography.h1(isDark ? Colors.white : Colors.black),
                ),
                SizedBox(height: 10.h),
                Text(
                  'A 6-digit code was sent to',
                  style: AppTypography.bodyMedium(isDark ? Colors.white70 : Colors.black87),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 4.h),
                Text(
                  widget.displayNumber ?? widget.phoneNumber,
                  style: AppTypography.bodyLarge(const Color(0xFF4A54E5)),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 32.h),

                // ── OTP boxes ───────────────────────────────────────────────
                AnimatedBuilder(
                  animation: _shakeAnimation,
                  builder: (context, child) {
                    return Transform.translate(
                      offset: Offset(
                        _shakeAnimation.value *
                            (_shakeController.status ==
                                    AnimationStatus.forward
                                ? 1
                                : -1),
                        0,
                      ),
                      child: child,
                    );
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(6, (index) {
                      final filled = _controllers[index].text.isNotEmpty;
                      return SizedBox(
                        width: 46.w,
                        height: 58.h,
                        child: TextField(
                          controller: _controllers[index],
                          focusNode: _focusNodes[index],
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          maxLength: 1,
                          onChanged: (v) => _onChanged(v, index),
                          style: GoogleFonts.poppins(
                            fontSize: 22.sp,
                            fontWeight: FontWeight.w700,
                            color: filled
                                ? const Color(0xFF4A54E5)
                                : (isDark ? Colors.white : Colors.black87),
                          ),
                          decoration: InputDecoration(
                            counterText: '',
                            filled: true,
                            fillColor: filled
                                ? const Color(0xFFB2CDFF)
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : const Color(0xFFE8EEFF)),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12.r),
                              borderSide: BorderSide(
                                color: isDark
                                    ? Colors.white24
                                    : const Color(0xFFB0C4F8),
                                width: 1.2,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12.r),
                              borderSide: BorderSide(
                                color: isDark
                                    ? Colors.white24
                                    : const Color(0xFFB0C4F8),
                                width: 1.2,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12.r),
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
                ),

                SizedBox(height: 32.h),

                // ── Verify button ───────────────────────────────────────────
                Obx(() => CustomButton(
                      text: authController.isLoading.value
                          ? 'Verifying...'
                          : 'Verify & Continue',
                      isBlue: true,
                      onPressed: () {
                        if (!authController.isLoading.value) {
                          _verifyOtp();
                        }
                      },
                    )),

                SizedBox(height: 24.h),

                // ── Resend row ──────────────────────────────────────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      "Didn't receive the code? ",
                      style: AppTypography.label(isDark ? Colors.white70 : Colors.black54),
                    ),
                    GestureDetector(
                      onTap: _canResend
                          ? () async {
                              _startResendTimer();
                              await _sendFirebaseOtp();
                            }
                          : null,
                      child: Text(
                        _canResend
                            ? 'Resend'
                            : 'Resend in ${_resendSeconds}s',
                        style: AppTypography.label(_canResend
                            ? const Color(0xFF4A54E5)
                            : (isDark ? Colors.white38 : Colors.black38)),
                      ),
                    ),
                  ],
                ),

                const Spacer(flex: 3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
