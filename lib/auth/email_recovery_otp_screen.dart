import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/services/email_recovery_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';

class EmailRecoveryOtpScreen extends StatefulWidget {
  const EmailRecoveryOtpScreen({
    super.key,
    required this.email,
    required this.send,
    required this.verify,
    required this.onVerified,
  });

  final String email;
  final EmailRecoverySend send;
  final EmailRecoveryVerify verify;
  final Future<void> Function(String recoveryToken) onVerified;

  static const resendCooldownSeconds = 30;

  @override
  State<EmailRecoveryOtpScreen> createState() => _EmailRecoveryOtpScreenState();
}

class _EmailRecoveryOtpScreenState extends State<EmailRecoveryOtpScreen> {
  final _codeController = TextEditingController();
  bool _busy = false;
  bool _done = false;
  String? _error;
  int _resendIn = EmailRecoveryOtpScreen.resendCooldownSeconds;
  Timer? _cooldown;

  @override
  void initState() {
    super.initState();
    _startCooldown();
  }

  @override
  void dispose() {
    _cooldown?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _cooldown?.cancel();
    _resendIn = EmailRecoveryOtpScreen.resendCooldownSeconds;
    _cooldown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _resendIn = _resendIn > 0 ? _resendIn - 1 : 0);
      if (_resendIn == 0) timer.cancel();
    });
  }

  Future<void> _verify() async {
    if (_busy || _done) return;
    final code = _codeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'Enter the 6-digit code from your email.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.verify(widget.email, code);
    if (!mounted) return;
    if (!result.ok) {
      setState(() {
        _busy = false;
        _error = result.message ?? 'Could not verify the code. Try again.';
      });
      return;
    }
    _done = true;
    final token = result.recoveryToken;
    if (token == null || token.isEmpty) {
      setState(() {
        _done = false;
        _busy = false;
        _error = 'The server did not return a recovery token.';
      });
      return;
    }
    await widget.onVerified(token);
  }

  Future<void> _resend() async {
    if (_busy || _resendIn > 0) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.send(widget.email);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result.ok) {
      setState(() => _error = result.message ?? 'Could not resend the code.');
      return;
    }
    _codeController.clear();
    _startCooldown();
    RidenSnackbar.success(
      title: 'Code sent',
      message: 'We sent a new 6-digit code to your registered email.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final text = isDark ? Colors.white : Colors.black;
    final soft = isDark ? Colors.white70 : Colors.black87;
    return BackgroundImage(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 24.w),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: 20.h),
                Row(
                  children: [
                    GestureDetector(
                      key: const Key('email-otp-back'),
                      onTap: () => Navigator.of(context).maybePop(),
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
                SizedBox(height: 40.h),
                Text('Verify your email', style: AppTypography.h1(text)),
                SizedBox(height: 12.h),
                Text(
                  'We sent a 6-digit code to your registered email '
                  '(${_maskEmail(widget.email)}).',
                  style: AppTypography.bodyMedium(soft),
                ),
                SizedBox(height: 28.h),
                TextField(
                  key: const Key('email-otp-code'),
                  controller: _codeController,
                  enabled: !_busy,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 6,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (value) {
                    if (_error != null) setState(() => _error = null);
                    if (value.length == 6) _verify();
                  },
                  style: AppTypography.h2(
                    const Color(0xFF4A54E5),
                  ).copyWith(letterSpacing: 12),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: '••••••',
                    filled: true,
                    fillColor: isDark
                        ? Colors.white.withValues(alpha: 0.1)
                        : const Color(0xFFE8EEFF),
                  ),
                ),
                if (_error != null) ...[
                  SizedBox(height: 12.h),
                  Text(
                    _error!,
                    key: const Key('email-otp-error'),
                    style: AppTypography.bodySmall(const Color(0xFFFF6B6B)),
                  ),
                ],
                SizedBox(height: 28.h),
                CustomButton(
                  key: const Key('email-otp-verify'),
                  text: _busy ? 'Please wait...' : 'Verify',
                  isBlue: true,
                  onPressed: () {
                    if (!_busy) _verify();
                  },
                ),
                SizedBox(height: 20.h),
                Center(
                  child: TextButton(
                    key: const Key('email-otp-resend'),
                    onPressed: (_busy || _resendIn > 0) ? null : _resend,
                    child: Text(
                      _resendIn > 0 ? 'Resend in ${_resendIn}s' : 'Resend',
                      style: AppTypography.label(
                        _resendIn > 0
                            ? (isDark ? Colors.white38 : Colors.black38)
                            : const Color(0xFF7B8CFF),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _maskEmail(String email) {
  final at = email.indexOf('@');
  if (at < 1) return 'your registered email';
  final local = email.substring(0, at);
  final visible = local.length <= 2 ? local[0] : local.substring(0, 2);
  return '$visible${'•' * (local.length - visible.length)}${email.substring(at)}';
}
