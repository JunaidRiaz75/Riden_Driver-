import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/auth/account_recovery_screen.dart';
import 'package:riden_driver_app/auth/email_recovery_otp_screen.dart';
import 'package:riden_driver_app/auth/device_check_screen.dart'
    show maskPhone, splitE164;
import 'package:riden_driver_app/auth/phone_verification.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';
import 'package:riden_driver_app/auth/sign_in_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/email_recovery_service.dart';
import 'package:riden_driver_app/services/country_service.dart';
import 'package:riden_driver_app/services/phone_verify_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';

/// The mandatory phone-verification step. It texts the number already saved
/// on the driver's account (Firebase phone auth on a secondary app, so a
/// Google / Apple session is untouched), then POST /users/me/phone with the
/// Firebase ID token confirms it on the server.
///
/// No saved number (most Google / Apple sign-ups), a wrong one, or one the
/// server refuses (in use / invalid): the driver types a mobile number and
/// verifies that instead ("Try another way" → "Use a different number").
///
/// There is no back and no skip: only "Sign out". Once verified the driver
/// continues to the normal landing ([goAfterSignIn]) or [onVerified].
class PhoneVerifyGateScreen extends StatefulWidget {
  const PhoneVerifyGateScreen({
    super.key,
    this.initialPhone,
    this.autoSend = false,
    this.onVerified,
    this.verifier,
    this.submit,
    this.emailSend,
    this.emailVerify,
    this.recoveryPhoneVerify,
    this.recoveryRequestSubmit,
  });

  /// Registered number to verify; defaults to the account's saved number.
  final String? initialPhone;

  /// Kept for compatibility with sign-up callers. Registered-number
  /// verification always sends immediately.
  final bool autoSend;

  /// Where to go once verified; defaults to [goAfterSignIn].
  final VoidCallback? onVerified;

  /// Test seams: the SMS step and the server call.
  final PhoneSmsVerifier? verifier;
  final Future<PhoneSubmitResult> Function(String phone, String idToken)?
  submit;
  final EmailRecoverySend? emailSend;
  final EmailRecoveryVerify? emailVerify;
  final RecoveryPhoneVerify? recoveryPhoneVerify;
  final RecoveryRequestSubmit? recoveryRequestSubmit;

  static int _openCount = 0;

  /// Whether the screen is on the stack (so a 403 doesn't stack another).
  static bool get isOpen => _openCount > 0;

  /// Seconds before "Resend" is offered again.
  static const resendCooldownSeconds = 30;

  @override
  State<PhoneVerifyGateScreen> createState() => _PhoneVerifyGateScreenState();
}

enum _Stage { code, number, alternatives }

class _PhoneVerifyGateScreenState extends State<PhoneVerifyGateScreen> {
  final _codeController = TextEditingController();
  final _auth = Get.find<AuthController>();
  late final PhoneSmsVerifier _verifier =
      widget.verifier ?? FirebasePhoneSmsVerifier();

  _Stage _stage = _Stage.code;
  bool _busy = false;
  bool _done = false;
  bool _codeSent = false;
  String? _error;
  String? _registeredPhone;
  String? _recoveryToken;

  /// The number being verified: the saved one, or one the driver typed.
  String? _targetPhone;
  final _phoneController = TextEditingController();
  Country _country = CountryService.fallback;
  int _resendIn = 0;
  Timer? _cooldown;

  @override
  void initState() {
    super.initState();
    PhoneVerifyGateScreen._openCount++;
    final raw = (widget.initialPhone ?? _auth.userPhone.value).trim();
    if (PhoneVerification.isValidE164(raw)) {
      _registeredPhone = raw;
      _targetPhone = raw;
      final parsed = splitE164(raw);
      if (parsed != null) _country = parsed.country;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _send();
      });
    } else {
      // Nothing usable on file (a sign-in can save an email placeholder):
      // ask for a mobile number.
      _stage = _Stage.number;
      CountryService.detect()
          .then((c) {
            if (mounted &&
                _stage == _Stage.number &&
                _phoneController.text.isEmpty) {
              setState(() => _country = c);
            }
          })
          .catchError((_) {});
    }
  }

  @override
  void dispose() {
    PhoneVerifyGateScreen._openCount--;
    _cooldown?.cancel();
    _codeController.dispose();
    _phoneController.dispose();
    unawaited(_verifier.signOut());
    super.dispose();
  }

  void _toast(String kind, String title, String message) {
    try {
      if (kind == 'error') {
        RidenSnackbar.error(title: title, message: message);
      } else if (kind == 'warning') {
        RidenSnackbar.warning(title: title, message: message);
      } else {
        RidenSnackbar.success(title: title, message: message);
      }
    } catch (_) {}
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
    _toast('error', 'Phone verification', message);
  }

  void _startCooldown() {
    _cooldown?.cancel();
    _resendIn = PhoneVerifyGateScreen.resendCooldownSeconds;
    _cooldown = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn = _resendIn > 0 ? _resendIn - 1 : 0);
      if (_resendIn == 0) t.cancel();
    });
  }

  String get _maskedEmail {
    final email = _auth.userEmail.value.trim();
    final at = email.indexOf('@');
    if (at < 1) return 'your registered email';
    final local = email.substring(0, at);
    final visible = local.length <= 2 ? local[0] : local.substring(0, 2);
    return '$visible${'•' * (local.length - visible.length)}${email.substring(at)}';
  }

  /// "Send code" on the number step: verify the typed number instead.
  void _sendTyped() {
    if (_busy) return;
    final e164 = PhoneVerification.toE164(_country, _phoneController.text);
    if (e164 == null) {
      _fail('Enter a valid mobile number, including the area code.');
      return;
    }
    _targetPhone = e164;
    _codeSent = false;
    _send();
  }

  void _useDifferentNumber() {
    _cooldown?.cancel();
    setState(() {
      _stage = _Stage.number;
      _error = null;
      _resendIn = 0;
      _codeController.clear();
    });
  }

  Future<void> _send({bool resend = false}) async {
    if (_busy) return;
    final e164 = _targetPhone;
    if (e164 == null) {
      setState(() => _stage = _Stage.number);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await _verifier.sendCode(
      e164,
      resend: resend,
      onCodeSent: () {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _codeSent = true;
          _stage = _Stage.code;
          _codeController.clear();
        });
        _startCooldown();
        _toast(
          'success',
          'Code sent',
          'We sent a 6-digit code to ${maskPhone(e164)}.',
        );
      },
      // Android read the SMS itself: straight to the server.
      onAutoVerified: (idToken) => _finish(e164, idToken),
      onFailed: (e) => _fail(e.message),
    );
  }

  Future<void> _verify() async {
    if (_busy) return;
    final code = _codeController.text.trim();
    final phone = _targetPhone;
    if (phone == null) return;
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _fail('Enter the 6-digit code from the text message.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final String idToken;
    try {
      idToken = await _verifier.confirmCode(code);
    } on PhoneSmsError catch (e) {
      _codeController.clear();
      _fail(e.message);
      return;
    } catch (_) {
      _codeController.clear();
      _fail('Could not check the code. Please try again.');
      return;
    }
    if (_recoveryToken != null) {
      await _finishRecoveryPhone(idToken);
    } else {
      await _finish(phone, idToken);
    }
  }

  Future<void> _finish(String phone, String idToken) async {
    if (_done) return;
    if (mounted) setState(() => _busy = true);
    final result = await (widget.submit ?? submitVerifiedPhone)(phone, idToken);
    await _verifier.signOut();
    if (!result.ok) {
      if (!mounted) return;
      _codeController.clear();
      _fail(result.message ?? 'Could not save your number. Please try again.');
      // The number itself was refused: let the driver enter another one.
      if (mounted &&
          (result.code == 'PHONE_IN_USE' || result.code == 'PHONE_INVALID')) {
        setState(() => _stage = _Stage.number);
      }
      return;
    }
    _done = true;
    await _auth.applyVerifiedPhone(result.phone ?? phone);
    _toast('success', 'Phone verified', 'Your mobile number is confirmed.');
    // The code field's number pad has no return key of its own to resign
    // through — without this, it stays on screen, floating over whatever
    // this navigates to next.
    FocusManager.instance.primaryFocus?.unfocus();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
    (widget.onVerified ?? goAfterSignIn)();
  }

  Future<void> _signOut() async {
    await _verifier.signOut();
    await _auth.logout(showSnackbar: false);
    Get.offAll(() => const SignInScreen());
  }

  void _tryAnotherWay() {
    _cooldown?.cancel();
    setState(() {
      _stage = _Stage.alternatives;
      _error = null;
      _resendIn = 0;
      _codeController.clear();
    });
  }

  Future<void> _sendEmailOtp() async {
    final email = _auth.userEmail.value.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _fail('No registered email is available for this account.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await (widget.emailSend ?? sendRecoveryEmailOtp)(email);
    if (!mounted) return;
    if (!result.ok) {
      _fail(result.message ?? 'Could not send the email code. Try again.');
      return;
    }
    setState(() => _busy = false);
    await Get.to(
      () => EmailRecoveryOtpScreen(
        email: email,
        send: widget.emailSend ?? sendRecoveryEmailOtp,
        verify: widget.emailVerify ?? verifyRecoveryEmailOtp,
        onVerified: _completeEmailVerification,
      ),
    );
  }

  Future<void> _completeEmailVerification(String recoveryToken) async {
    if (_done) return;
    _recoveryToken = recoveryToken;
    await _sendRecoveryPhoneOtp();
  }

  Future<void> _sendRecoveryPhoneOtp() async {
    final phone = _registeredPhone;
    if (phone == null) {
      _fail('No registered phone is available for this account.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await _verifier.sendCode(
      phone,
      onCodeSent: () {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _codeSent = true;
          _stage = _Stage.code;
          _codeController.clear();
        });
        _startCooldown();
        Get.back();
      },
      onAutoVerified: (idToken) => _finishRecoveryPhone(idToken),
      onFailed: (e) => _fail(e.message),
    );
  }

  Future<void> _finishRecoveryPhone(String idToken) async {
    final recoveryToken = _recoveryToken;
    final phone = _registeredPhone;
    if (recoveryToken == null || phone == null) return;
    if (mounted) setState(() => _busy = true);
    final phoneResult =
        await (widget.recoveryPhoneVerify ?? verifyRecoveryPhoneOtp)(
          recoveryToken: recoveryToken,
          phone: phone,
          idToken: idToken,
        );
    await _verifier.signOut();
    if (!phoneResult.ok || phoneResult.recoveryToken == null) {
      if (!mounted) return;
      _fail(
        phoneResult.message ??
            'Could not verify your registered phone. Try again.',
      );
      return;
    }
    final requestResult =
        await (widget.recoveryRequestSubmit ?? submitRecoveryRequest)(
          recoveryToken: phoneResult.recoveryToken!,
          name: _auth.userFullName.value.trim(),
          email: _auth.userEmail.value.trim(),
          phoneOnFile: phone,
          licenseNumber: _auth.userLicenceNumber.value.trim(),
          note: 'I lost access to my old phone.',
        );
    if (!requestResult.ok) {
      if (!mounted) return;
      _fail(
        requestResult.message ??
            'Could not submit your recovery request. Try again.',
      );
      return;
    }
    _done = true;
    await _auth.applyVerifiedPhone(phone);
    if (!mounted) return;
    _toast(
      'success',
      'Recovery request sent',
      'Your account recovery request was submitted.',
    );
    (widget.onVerified ?? goAfterSignIn)();
  }

  Future<void> _openContactSupport() async {
    await Get.to(
      () => AccountRecoveryScreen(
        requestFormOnly: true,
        initialName: _auth.userFullName.value,
        initialEmail: _auth.userEmail.value,
        initialPhone: _registeredPhone ?? _auth.userPhone.value,
        initialLicense: _auth.userLicenceNumber.value,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final text = isDark ? Colors.white : Colors.black;
    final soft = isDark ? Colors.white70 : Colors.black87;
    return PopScope(
      canPop: false,
      child: BackgroundImage(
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
                      Text(
                        'RIDEN',
                        style: GoogleFonts.audiowide(
                          fontSize: 32.sp,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 2,
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.2)
                              : AppColors.primaryBlue.withValues(alpha: 0.3),
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        key: const Key('phone-gate-sign-out'),
                        onPressed: _busy ? null : _signOut,
                        child: Text(
                          'Sign out',
                          style: AppTypography.bodyMedium(
                            const Color(0xFF7B8CFF),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 40.h),
                  Text(
                    _stage == _Stage.code
                        ? 'Verify your phone'
                        : _stage == _Stage.number
                        ? 'Add your mobile number'
                        : 'Try another way',
                    style: AppTypography.h1(text),
                  ),
                  SizedBox(height: 12.h),
                  Text(
                    _stage == _Stage.number
                        ? 'Riden needs a mobile number to reach you about your '
                              "trips and your account. We'll text you a "
                              '6-digit code to confirm it.'
                        : _stage == _Stage.code
                        ? _targetPhone == null
                              ? "We couldn't find a registered mobile number "
                                    'for your account. Try another way to get help.'
                              : '${_busy ? (_codeSent ? 'Sending another' : 'Sending') : (_codeSent ? 'We sent' : 'Could not send')} a 6-digit code '
                                    'to ${maskPhone(_targetPhone!)}. '
                                    'Enter the code to continue.'
                        : 'Choose another way to verify your account. Use '
                              'your registered email, or contact support if you '
                              'cannot access it.',
                    style: AppTypography.bodyMedium(soft),
                  ),
                  SizedBox(height: 28.h),
                  if (_stage == _Stage.number) ...[
                    _numberField(isDark),
                    SizedBox(height: 20.h),
                    CustomButton(
                      key: const Key('phone-gate-send'),
                      text: _busy ? 'Please wait...' : 'Send code',
                      isBlue: true,
                      onPressed: _sendTyped,
                    ),
                    SizedBox(height: 8.h),
                    TextButton(
                      key: const Key('phone-gate-number-other-way'),
                      onPressed: _busy ? null : _tryAnotherWay,
                      child: Text(
                        'Try another way',
                        style: AppTypography.label(const Color(0xFF7B8CFF)),
                      ),
                    ),
                  ],
                  if (_stage == _Stage.code && _targetPhone != null)
                    _codeField(isDark),
                  if (_stage == _Stage.alternatives) ...[
                    ListTile(
                      key: const Key('phone-gate-new-number-option'),
                      leading: const Icon(Icons.phone_iphone),
                      title: Text(
                        _registeredPhone == null
                            ? 'Add a mobile number'
                            : 'Use a different number',
                      ),
                      subtitle: const Text('We text a 6-digit code to it'),
                      onTap: _useDifferentNumber,
                    ),
                    ListTile(
                      key: const Key('phone-gate-email-option'),
                      leading: const Icon(Icons.email_outlined),
                      title: const Text('Use registered email'),
                      subtitle: Text('Email OTP · $_maskedEmail'),
                      onTap: _busy ? null : _sendEmailOtp,
                    ),
                    SizedBox(height: 12.h),
                    CustomButton(
                      key: const Key('phone-gate-contact-support'),
                      text: 'Contact support',
                      isBlue: true,
                      onPressed: _openContactSupport,
                    ),
                  ],
                  if (_error != null) ...[
                    SizedBox(height: 12.h),
                    Text(
                      _error!,
                      key: const Key('phone-gate-error'),
                      style: AppTypography.bodySmall(const Color(0xFFFF6B6B)),
                    ),
                  ],
                  SizedBox(height: 28.h),
                  if (_stage == _Stage.code && _targetPhone != null)
                    CustomButton(
                      key: const Key('phone-gate-primary'),
                      text: _busy ? 'Please wait...' : 'Verify',
                      isBlue: true,
                      onPressed: () {
                        if (!_busy) _verify();
                      },
                    ),
                  if (_stage == _Stage.code && _targetPhone != null) ...[
                    SizedBox(height: 20.h),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton(
                          key: const Key('phone-gate-try-another-way'),
                          onPressed: _busy ? null : _tryAnotherWay,
                          child: Text(
                            'Try another way',
                            style: AppTypography.label(const Color(0xFF7B8CFF)),
                          ),
                        ),
                        TextButton(
                          key: const Key('phone-gate-resend'),
                          onPressed: (_busy || _resendIn > 0)
                              ? null
                              : () => _send(resend: true),
                          child: Text(
                            _resendIn > 0
                                ? 'Resend in ${_resendIn}s'
                                : 'Resend',
                            style: AppTypography.label(
                              _resendIn > 0
                                  ? (isDark ? Colors.white38 : Colors.black38)
                                  : const Color(0xFF7B8CFF),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  SizedBox(height: 32.h),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _numberField(bool isDark) => CustomTextField(
    key: const Key('phone-gate-number'),
    label: 'Mobile number',
    hintText: 'Enter your mobile number',
    controller: _phoneController,
    keyboardType: TextInputType.phone,
    prefixIcon: SizedBox(
      width: 90,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: DropdownButtonHideUnderline(
          child: DropdownButton<Country>(
            key: const Key('phone-gate-country'),
            value: _country,
            items: CountryService.countries
                .map(
                  (c) => DropdownMenuItem<Country>(
                    value: c,
                    child: Text(
                      '${c.flag} ${c.dialCode}',
                      style: TextStyle(
                        color: isDark ? Colors.white : Colors.black,
                        fontSize: 13.sp,
                      ),
                    ),
                  ),
                )
                .toList(),
            onChanged: _busy
                ? null
                : (c) => setState(() {
                    if (c != null) _country = c;
                  }),
            dropdownColor: context.sheetBackground,
            icon: const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );

  Widget _codeField(bool isDark) => TextField(
    key: const Key('phone-gate-code'),
    controller: _codeController,
    enabled: !_busy,
    autofocus: true,
    keyboardType: TextInputType.number,
    textAlign: TextAlign.center,
    maxLength: 6,
    autofillHints: const [AutofillHints.oneTimeCode],
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    onChanged: (v) {
      if (_error != null) setState(() => _error = null);
      if (v.length == 6) _verify();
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
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.r),
        borderSide: BorderSide(
          color: isDark ? Colors.white24 : const Color(0xFFB0C4F8),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.r),
        borderSide: BorderSide(
          color: isDark ? Colors.white24 : const Color(0xFFB0C4F8),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.r),
        borderSide: const BorderSide(color: Color(0xFF4A54E5), width: 2),
      ),
    ),
  );
}
