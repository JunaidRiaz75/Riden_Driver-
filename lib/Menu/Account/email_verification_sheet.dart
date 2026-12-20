import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';

/// "Check your inbox" sheet shown after sending the driver a Firebase
/// email-verification link. Since verification happens by tapping a link
/// (not typing a code), this can't know the moment it happens — it polls
/// in the background while open, plus offers a manual check/resend.
class EmailVerificationSheet extends StatefulWidget {
  final String email;
  final VoidCallback onVerified;
  final VoidCallback? onBack;

  const EmailVerificationSheet({
    super.key,
    required this.email,
    required this.onVerified,
    this.onBack,
  });

  @override
  State<EmailVerificationSheet> createState() => _EmailVerificationSheetState();
}

class _EmailVerificationSheetState extends State<EmailVerificationSheet>
    with WidgetsBindingObserver {
  final authController = Get.find<AuthController>();
  bool _checking = false;
  bool _resending = false;
  bool _verified = false;
  int _resendSeconds = 60;
  bool _canResend = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startResendTimer();
    _startPolling();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The driver taps the link in their mail app and comes straight back here.
  /// Re-check the moment the app is in the foreground again so they never have
  /// to press anything — the 5s poll would otherwise leave a visible lag, and
  /// it does not run while the app is backgrounded.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!mounted || _verified) return;
    _checkNow(silent: true);
  }

  /// Opens the device's mail app. iOS has a dedicated scheme; on Android we
  /// try Gmail first and fall back to whatever handles mail. Failing to open
  /// is not an error worth interrupting the driver for — the link still works
  /// from wherever they read mail.
  Future<void> _openMailApp() async {
    for (final uri in [
      Uri.parse('message://'), // iOS Mail
      Uri.parse('googlegmail://'),
      Uri.parse('ms-outlook://'),
      Uri.parse('mailto:'), // last resort: whatever handles mail
    ]) {
      try {
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
          return;
        }
      } catch (_) {
        // Try the next scheme.
      }
    }
  }

  void _startResendTimer() {
    _resendSeconds = 60;
    _canResend = false;
    Future.doWhile(() async {
      await Future.delayed(const Duration(seconds: 1));
      if (!mounted || _verified) return false;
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

  void _startPolling() {
    Future.doWhile(() async {
      await Future.delayed(const Duration(seconds: 5));
      if (!mounted || _verified) return false;
      final verified = await authController.checkEmailVerification();
      if (verified && mounted) {
        setState(() => _verified = true);
        widget.onVerified();
        return false;
      }
      return true;
    });
  }

  Future<void> _checkNow({bool silent = false}) async {
    if (_checking) return;
    if (mounted) setState(() => _checking = !silent);
    final verified = await authController.checkEmailVerification();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _verified = verified;
    });
    if (verified) {
      widget.onVerified();
    } else if (!silent) {
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    }
  }

  Future<void> _resend() async {
    setState(() => _resending = true);
    await authController.sendEmailVerificationLink(widget.email);
    if (!mounted) return;
    setState(() => _resending = false);
    _startResendTimer();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.6,
          maxWidth: TabletLayout.sheetMaxWidth(context),
        ),
        child: Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF100D30) : const Color(0xFFE7EFFC),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(30.r),
              topRight: Radius.circular(30.r),
            ),
          ),
          child: CustomPaint(
            painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: !isDark),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RidenDragHandle(onDismiss: widget.onBack ?? () => Navigator.maybePop(context)),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 20.h),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.mark_email_unread_outlined,
                          size: 48.sp, color: isDark ? Colors.white70 : Colors.black54),
                      SizedBox(height: 16.h),
                      Text(
                        "Check Your Inbox",
                        style: AppTypography.h2(isDark ? Colors.white : Colors.black),
                      ),
                      SizedBox(height: 12.h),
                      Text(
                        "We sent a verification link to ${widget.email}. Open it and tap the link — when you come back, this updates on its own.",
                        textAlign: TextAlign.center,
                        style: AppTypography.bodyMedium(isDark ? Colors.white70 : Colors.black87)
                            .copyWith(height: 1.5),
                      ),
                      SizedBox(height: 24.h),
                      RidenSubmitButton(
                        text: "Open Email App",
                        onTap: _openMailApp,
                        isLoading: _checking,
                      ),
                      SizedBox(height: 16.h),
                      GestureDetector(
                        onTap: () => _checkNow(),
                        child: Text(
                          _checking ? 'Checking…' : 'Check again',
                          style: AppTypography.label(isDark ? Colors.white70 : Colors.black87),
                        ),
                      ),
                      SizedBox(height: 12.h),
                      GestureDetector(
                        onTap: _canResend && !_resending ? _resend : null,
                        child: Text(
                          _resending
                              ? 'Sending...'
                              : (_canResend ? 'Resend Email' : 'Resend in ${_resendSeconds}s'),
                          style: AppTypography.label(
                            _canResend && !_resending
                                ? (isDark ? Colors.white : Colors.black)
                                : (isDark ? Colors.white38 : Colors.black38),
                          ),
                        ),
                      ),
                      SizedBox(height: 12.h),
                    ],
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
