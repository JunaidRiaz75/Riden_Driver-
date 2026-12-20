import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/auth/account_recovery_screen.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';

/// The email fallback for DeviceCheckScreen's phone step-up. It requests a
/// code using the pending challenge's mfa_token, then verifies that code.
class DeviceEmailCheckScreen extends StatefulWidget {
  /// Where to go once signed in; defaults to [goAfterSignIn].
  final void Function()? onSignedIn;
  final Future<bool> Function()? onEmailOtpRequested;

  const DeviceEmailCheckScreen({
    super.key,
    this.onSignedIn,
    this.onEmailOtpRequested,
  });

  @override
  State<DeviceEmailCheckScreen> createState() => _DeviceEmailCheckScreenState();
}

class _DeviceEmailCheckScreenState extends State<DeviceEmailCheckScreen> {
  final _codeController = TextEditingController();
  final authController = Get.find<AuthController>();
  bool _busy = false;
  bool _sendingCode = false;
  bool _codeSent = false;
  int _resendSeconds = 0;
  Timer? _timer;

  String get _emailDestination {
    final hint = authController.pendingDeviceCheck.value?.emailHint ?? '';
    return hint.isEmpty ? 'the email address on your account' : hint;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sendEmailOtp();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _startResendTimer() {
    setState(() => _resendSeconds = 60);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() {
        if (_resendSeconds > 0) {
          _resendSeconds--;
        } else {
          t.cancel();
        }
      });
    });
  }

  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
  }

  Future<void> _verify() async {
    if (_busy || !_codeSent) return;
    final code = _codeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      RidenSnackbar.error(
        title: 'Invalid code',
        message: 'Enter the 6-digit code sent to your email.',
      );
      return;
    }
    setState(() => _busy = true);
    final ok = await authController.completeEmailDeviceCheck(code);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _dismissKeyboard();
      (widget.onSignedIn ?? goAfterSignIn)();
    }
  }

  Future<void> _resend() async {
    if (_busy || _resendSeconds > 0) return;
    await _sendEmailOtp();
  }

  Future<void> _sendEmailOtp() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _sendingCode = true;
    });
    final sent = widget.onEmailOtpRequested != null
        ? await widget.onEmailOtpRequested!()
        : await authController.sendDeviceEmailOtp();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sendingCode = false;
      if (sent) {
        _codeSent = true;
        _codeController.clear();
      }
    });
    if (sent) {
      _startResendTimer();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canResend = _resendSeconds <= 0 && !_busy;
    return BackgroundImage(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: true,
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
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.2)
                            : AppColors.primaryBlue.withValues(alpha: 0.3),
                      ),
                    ),
                  ],
                ),
                const Spacer(flex: 1),
                Text(
                  'Verify Your Email',
                  style: AppTypography.h1(isDark ? Colors.white : Colors.black),
                ),
                SizedBox(height: 12.h),
                Text(
                  _codeSent
                      ? 'We sent a 6-digit sign-in code to $_emailDestination.'
                      : 'We will send a 6-digit sign-in code to $_emailDestination.',
                  style: AppTypography.bodyMedium(
                    isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
                SizedBox(height: 24.h),
                CustomTextField(
                  label: 'Email code',
                  hintText: 'Enter 6-digit code',
                  controller: _codeController,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  onTapOutside: (_) => _dismissKeyboard(),
                ),
                SizedBox(height: 24.h),
                CustomButton(
                  text: _busy
                      ? (_sendingCode ? 'Sending code...' : 'Verifying...')
                      : _codeSent
                      ? 'Verify Code'
                      : 'Send Code',
                  isBlue: true,
                  onPressed: () {
                    if (!_busy) {
                      if (_codeSent) {
                        _verify();
                      } else {
                        _sendEmailOtp();
                      }
                    }
                  },
                ),
                SizedBox(height: 18.h),
                Center(
                  child: GestureDetector(
                    key: const Key('device_email_resend'),
                    onTap: canResend ? _resend : null,
                    child: Text(
                      _resendSeconds <= 0
                          ? _codeSent
                                ? 'Resend code'
                                : 'Send code'
                          : 'Resend in ${_resendSeconds}s',
                      style: AppTypography.bodyMedium(
                        canResend
                            ? AppColors.primaryBlue
                            : (isDark ? Colors.white38 : Colors.black38),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 18.h),
                Center(
                  child: GestureDetector(
                    key: const Key('device_email_recover_account'),
                    onTap: () => Get.to(
                      () => const AccountRecoveryScreen(requestFormOnly: true),
                    ),
                    child: Text(
                      "Can't access this email either? Recover your account.",
                      textAlign: TextAlign.center,
                      style: AppTypography.bodySmall(
                        isDark ? Colors.white54 : Colors.black54,
                      ).copyWith(decoration: TextDecoration.underline),
                    ),
                  ),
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
