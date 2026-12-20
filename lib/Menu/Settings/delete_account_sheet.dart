// ignore_for_file: deprecated_member_use

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/auth/sign_in_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/account_deletion_repository.dart';
import 'package:riden_driver_app/services/apple_token_revoke.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

/// Menu → Settings → Delete account.
///
/// Two steps, mirroring the backend contract:
///
///   1. Re-authenticate (password, or Firebase phone auth for accounts with
///      no password) → a 10-minute deletion token, plus server-authored copy
///      describing what is removed and what is kept.
///   2. Type DELETE to confirm → the account enters a 30-day grace period.
///
/// Deletion is reversible during those 30 days: signing in cancels it. The
/// confirmation screen says so, because "permanently deleted" without that
/// caveat would be untrue.
class DeleteAccountSheet extends StatefulWidget {
  const DeleteAccountSheet({super.key});

  @override
  State<DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

enum _Step { reauth, confirm }

class _DeleteAccountSheetState extends State<DeleteAccountSheet> {
  final authController = Get.find<AuthController>();
  late final _repo = AccountDeletionRepository(authController.token.value);

  final _passwordCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  _Step _step = _Step.reauth;
  DeletionVerification? _verification;
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _reasonCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  // ── step 1 ───────────────────────────────────────────────────────────────

  Future<void> _verifyWithPassword() async {
    final pw = _passwordCtrl.text;
    if (pw.isEmpty) {
      RidenSnackbar.error(
        title: 'Password required',
        message: 'Enter your password to continue.',
      );
      return;
    }
    await _runVerify(password: pw);
  }

  /// For accounts created through phone or social sign-in, which have no
  /// password. Firebase has already authenticated this session, so its
  /// current id_token is the step-up the server accepts.
  Future<void> _verifyWithFirebase() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final token = await user?.getIdToken(true);
      if (token == null || token.isEmpty) {
        RidenSnackbar.error(
          title: 'Phone verification unavailable',
          message:
              'Sign out and sign in again with your phone number, then retry deleting your account.',
        );
        return;
      }
      await _runVerify(idToken: token);
    } catch (e) {
      debugPrint('delete.firebaseToken error: ${e.runtimeType}');
      RidenSnackbar.error(
        title: 'Verification failed',
        message: 'Please try again.',
      );
    }
  }

  Future<void> _runVerify({String? password, String? idToken}) async {
    setState(() => _busy = true);
    final res = await _repo.verify(password: password, idToken: idToken);
    if (!mounted) return;
    setState(() => _busy = false);

    if (!res.ok) {
      RidenSnackbar.error(
        title: res.badCredentials
            ? 'That didn\'t match'
            : "Couldn't verify your account",
        message: res.error ?? 'Please try again.',
      );
      return;
    }
    setState(() {
      _verification = res.data;
      _step = _Step.confirm;
    });
  }

  // ── step 2 ───────────────────────────────────────────────────────────────

  Future<void> _confirmDelete() async {
    final token = _verification?.deletionToken;
    if (token == null) return;

    setState(() => _busy = true);
    // Sign in with Apple accounts: revoke the Apple tokens first (shows the
    // Apple sheet once more). Best effort — never stops the deletion.
    await AppleTokenRevoke.beforeDeletion();
    // Dismissed before the request went out: nothing was deleted, the
    // session is still valid — treat it as a cancel.
    if (!mounted) return;
    final res = await _repo.confirm(
      deletionToken: token,
      reason: _reasonCtrl.text,
    );
    // From here on the sheet may have been dismissed while the request was in
    // flight. The outcome still applies: only the widget work is skipped.
    if (mounted) setState(() => _busy = false);

    if (!res.ok) {
      // A blocked deletion is not a failure to retry blindly — the driver has
      // to finish something first, and stays signed in.
      RidenSnackbar.error(
        title: res.blocked ? 'Finish your trip first' : "Couldn't delete",
        message: res.error ?? 'Please try again.',
      );
      return;
    }

    final message = res.data!;
    // Local session must go: the access token is invalid from here on,
    // whether or not the sheet is still open.
    try {
      await authController.logout(showSnackbar: false);
    } catch (e) {
      debugPrint('delete.logout error: ${e.runtimeType}');
    }
    try {
      await FirebaseAuth.instance.signOut();
    } catch (e) {
      debugPrint('delete.firebaseSignOut error: ${e.runtimeType}');
    }

    if (mounted) Navigator.of(context).pop();
    Get.offAll(() => const SignInScreen());
    RidenSnackbar.success(
      title: 'Account deletion scheduled',
      message: message,
    );
  }

  // ── ui ───────────────────────────────────────────────────────────────────

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;
  Color get _textColor => _isDark ? Colors.white : Colors.black;
  Color get _mutedColor => _isDark ? Colors.white60 : Colors.black54;
  Color get _hintColor => _isDark ? Colors.white38 : Colors.black38;
  Color get _cardBg =>
      _isDark ? Colors.white.withOpacity(0.05) : Colors.black.withOpacity(0.03);
  Color get _borderColor => RidenColors.divider;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    // Bottom-sheet content that must work with a keyboard open needs an
    // *explicit* height, not just Align: Get.bottomSheet hands its builder
    // unbounded height (it sizes the route to content), so Align(bottomCenter)
    // has no defined "bottom" to push the card against and is a no-op — the
    // short card (just a password field + button) ends up sitting wherever
    // it naturally flows, leaving a gap of dimmed Settings content showing
    // through above the keyboard instead of the card sitting flush on top of
    // it. Fixing the SizedBox's height to the screen height minus the
    // keyboard inset gives Align a real area to work with. The single outer
    // SingleChildScrollView is what lets the sheet shrink and scroll instead
    // of overflowing when the keyboard eats a big chunk of that height.
    final availableHeight = media.size.height - media.viewInsets.bottom;
    // While a request is in flight, back / barrier taps don't close the
    // sheet (the deletion would carry on unseen).
    return PopScope(
      canPop: !_busy,
      child: SizedBox(
        height: availableHeight,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            // 82% of the full screen when there's room (keyboard closed, same
            // as every other sheet in this app); clamped down to fit under the
            // keyboard when there isn't.
            constraints: BoxConstraints(
              maxHeight: (media.size.height * 0.82).clamp(0, availableHeight),
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            // Container/CustomPaint (the rounded background) now wraps the
            // handle too, not just the scrollable content — and the handle is
            // a sibling before the scroll view, not inside it, so a swipe on
            // it can't be captured by the scrollable (same fix as the other
            // sheets in this pass). SingleChildScrollView(reverse: true)
            // keeps its original job: scrolling the reauth step's content up
            // out from under the keyboard.
            child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(
                  radius: 30,
                  onlyTop: true,
                  lightMode: !_isDark,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(height: 12.h),
                    RidenDragHandle(onDismiss: () => Get.back()),
                    Flexible(
                      child: SingleChildScrollView(
                        reverse: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(height: 20.h),
                            Center(
                              child: Text(
                                'Delete account',
                                style: GoogleFonts.poppins(
                                  color: _textColor,
                                  fontSize: 22.sp,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            SizedBox(height: 16.h),
                            _step == _Step.reauth
                                ? _reauthStep()
                                : _confirmStep(),
                            SizedBox(height: 16.h),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _reauthStep() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'For your security, confirm your password before deleting your account.',
            style: AppTypography.bodyMedium(_mutedColor).copyWith(height: 1.5),
          ),
          SizedBox(height: 18.h),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: _cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _borderColor),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscure,
                    autofocus: true,
                    style: AppTypography.bodyLarge(_textColor),
                    decoration: InputDecoration(
                      hintText: 'Your password',
                      hintStyle: AppTypography.bodyLarge(_hintColor),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() => _obscure = !_obscure),
                  child: Icon(
                    _obscure ? Icons.visibility_off : Icons.visibility,
                    size: 20,
                    color: _mutedColor,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 14.h),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: RidenColors.primaryBlue,
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
              onPressed: _busy ? null : _verifyWithPassword,
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text('Continue', style: AppTypography.button(Colors.white)),
            ),
          ),
          // Phone/social accounts have no password; Firebase is their step-up.
          TextButton(
            onPressed: _busy ? null : _verifyWithFirebase,
            child: Text(
              'I signed in with my phone number',
              style: AppTypography.button(RidenColors.primaryBlue),
            ),
          ),
        ],
      ),
    );
  }

  Widget _confirmStep() {
    final v = _verification!;
    final typedDelete = _confirmCtrl.text.trim().toUpperCase() == 'DELETE';

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The 30-day window is the single most important fact here — without
          // it "delete" reads as instant and irreversible, which it isn't.
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: RidenColors.primaryBlue.withOpacity(0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              'Your account is scheduled for deletion in 30 days. Sign in again before then and it will be restored.',
              style: AppTypography.bodyMedium(_textColor).copyWith(height: 1.5),
            ),
          ),
          if (v.willDelete.isNotEmpty) ...[
            SizedBox(height: 18.h),
            Text(
              'WHAT WILL BE DELETED',
              style: AppTypography.bodySmall(
                _mutedColor,
              ).copyWith(letterSpacing: .8, fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 8.h),
            ...v.willDelete.map((line) => _bullet(line)),
          ],
          if (v.willRetain.isNotEmpty) ...[
            SizedBox(height: 16.h),
            Text(
              'WHAT WE KEEP',
              style: AppTypography.bodySmall(
                _mutedColor,
              ).copyWith(letterSpacing: .8, fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 8.h),
            ...v.willRetain.map((line) => _bullet(line)),
          ],
          SizedBox(height: 18.h),
          _field(_reasonCtrl, 'Why are you leaving? (optional)', maxLines: 2),
          SizedBox(height: 12.h),
          Text(
            'Type DELETE to confirm',
            style: AppTypography.bodySmall(_mutedColor),
          ),
          SizedBox(height: 6.h),
          _field(_confirmCtrl, 'DELETE', onChanged: (_) => setState(() {})),
          SizedBox(height: 16.h),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFEA4242),
                disabledBackgroundColor: const Color(
                  0xFFEA4242,
                ).withOpacity(0.35),
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
              // Enabled only once DELETE is typed — the server enforces this
              // too, but the button should not look available before then.
              onPressed: (_busy || !typedDelete) ? null : _confirmDelete,
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      'Delete my account',
                      style: AppTypography.button(Colors.white),
                    ),
            ),
          ),
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(
              'Keep my account',
              style: AppTypography.button(_mutedColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bullet(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 7, right: 10),
          child: Container(
            width: 4,
            height: 4,
            decoration: BoxDecoration(
              color: _mutedColor,
              shape: BoxShape.circle,
            ),
          ),
        ),
        Expanded(
          child: Text(text, style: AppTypography.bodyMedium(_mutedColor)),
        ),
      ],
    ),
  );

  Widget _field(
    TextEditingController ctrl,
    String hint, {
    int maxLines = 1,
    ValueChanged<String>? onChanged,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      color: _cardBg,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _borderColor),
    ),
    child: TextField(
      controller: ctrl,
      maxLines: maxLines,
      onChanged: onChanged,
      style: AppTypography.bodyLarge(_textColor),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: AppTypography.bodyLarge(_hintColor),
        border: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
      ),
    ),
  );
}
