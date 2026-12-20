import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/auth/account_recovery_screen.dart';
import 'package:riden_driver_app/auth/device_email_check_screen.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';
import 'package:riden_driver_app/auth/signup_otp_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/country_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';

/// The phone step-up a sign-in can be answered with (new phone, or the
/// account-takeover guard): the driver confirms the phone number on their
/// account, Firebase texts a code (the same SignupOtpScreen as signup), and
/// AuthController.completeDeviceCheck redeems the challenge at
/// POST /auth/verify-device. Only the account's own number can pass that
/// check, so when the challenge carries it (`mfa_phone`) the number is shown
/// masked and locked and the code goes there; the driver can't change it.
/// A challenge with email MFA also offers "Try another way"; choosing email
/// uses the normal device-check OTP flow and completes sign-in.
/// An older server sends no number: then the field is prefilled with the
/// best guess and stays editable.
class DeviceCheckScreen extends StatefulWidget {
  /// Prefill for the number (signup knows it); defaults to the challenge's
  /// own hint.
  final String? phone;
  final String? accountPhone;
  final String? emailAddress;
  final String? recoveryToken;
  final Future<bool> Function(String phone)? onPhoneVerified;
  final Future<bool> Function(String code)? onEmailVerified;
  final Future<bool> Function()? onEmailOtpRequested;

  /// Where to go once signed in; defaults to [goAfterSignIn].
  final void Function()? onSignedIn;

  /// "Lost this number? Recover your account." only makes sense for an
  /// existing account's own old number going stale — not after sign-up.
  final bool showRecoveryLink;

  const DeviceCheckScreen({
    super.key,
    this.phone,
    this.accountPhone,
    this.emailAddress,
    this.recoveryToken,
    this.onPhoneVerified,
    this.onEmailVerified,
    this.onEmailOtpRequested,
    this.onSignedIn,
    this.showRecoveryLink = true,
  });

  @override
  State<DeviceCheckScreen> createState() => _DeviceCheckScreenState();
}

class _DeviceCheckScreenState extends State<DeviceCheckScreen> {
  final _phoneController = TextEditingController();
  final _emailCodeController = TextEditingController();
  final authController = Get.find<AuthController>();
  Country _selectedCountry = CountryService.fallback;
  String? _selectedMfaType;
  bool _showEmailAlternative = false;
  bool _sendingEmailOtp = false;
  bool _emailOtpSent = false;

  /// The account's number from the challenge (E.164); empty from an older
  /// server. Captured once: the challenge is cleared after it is redeemed.
  String _accountPhone = '';
  String _accountPhoneMasked = '';

  bool get _phoneLocked => _accountPhone.isNotEmpty;

  List<String> get _mfaTypes =>
      authController.pendingDeviceCheck.value?.mfaTypes ??
      (widget.accountPhone?.isNotEmpty == true
          ? const ['phone_otp']
          : const []);

  bool get _hasPhoneChallenge =>
      _mfaTypes.contains('phone_otp') ||
      _mfaTypes.isEmpty ||
      (authController.pendingDeviceCheck.value?.accountPhone.isNotEmpty ??
          false) ||
      (widget.accountPhone?.isNotEmpty ?? false);

  bool get _isEmailChallenge => _selectedMfaType == 'email_otp';
  bool get _isPhoneChallenge => _selectedMfaType == 'phone_otp';

  String get _emailDestination {
    final hint = authController.pendingDeviceCheck.value?.emailHint ?? '';
    return hint.isEmpty ? 'the email address on your account' : hint;
  }

  String get _emailAddress {
    final challenge = authController.pendingDeviceCheck.value;
    final address =
        (widget.emailAddress ??
                challenge?.emailAddress ??
                authController.userEmail.value)
            .trim();
    return address.isNotEmpty ? address : authController.userEmail.value.trim();
  }

  @override
  void initState() {
    super.initState();
    final methods = _mfaTypes;
    if (_hasPhoneChallenge) {
      _selectedMfaType = 'phone_otp';
    } else if (methods.isNotEmpty) {
      _selectedMfaType = methods.first;
    }

    if (!_hasPhoneChallenge) {
      if (_isEmailChallenge) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _selectEmailCode();
        });
      }
      return;
    }
    final check = authController.pendingDeviceCheck.value;
    _accountPhone = (widget.accountPhone ?? check?.accountPhone ?? '').trim();
    if (_phoneLocked) {
      _accountPhoneMasked = (check?.accountPhoneMasked ?? '').isNotEmpty
          ? check!.accountPhoneMasked
          : maskPhone(_accountPhone);
      return;
    }

    final hint =
        (widget.phone ??
                authController.pendingDeviceCheck.value?.phoneHint ??
                '')
            .trim();
    final parsed = splitE164(hint);
    if (parsed != null) {
      _selectedCountry = parsed.country;
      _phoneController.text = parsed.local;
    } else {
      _phoneController.text = hint.replaceAll(RegExp(r'[^0-9]'), '');
      // Default the dial code to the user's local country.
      CountryService.detect().then((country) {
        if (mounted) setState(() => _selectedCountry = country);
      });
    }
  }

  void _selectMethod(String method) {
    setState(() {
      _showEmailAlternative = false;
      _selectedMfaType = method;
      if (method != 'email_otp') _emailOtpSent = false;
    });
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _emailCodeController.dispose();
    super.dispose();
  }

  Future<void> _sendPhoneCode() async {
    if (!_phoneLocked && _phoneController.text.trim().isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Please enter your phone number',
      );
      return;
    }
    final fullNumber = _phoneLocked
        ? _accountPhone
        : _selectedCountry.toE164(_phoneController.text);
    final done = widget.onSignedIn ?? goAfterSignIn;
    await Get.to(
      () => SignupOtpScreen(
        phoneNumber: fullNumber,
        displayNumber: _phoneLocked ? _accountPhoneMasked : null,
        onVerified: () async {
          final ok = widget.onPhoneVerified != null
              ? await widget.onPhoneVerified!(fullNumber)
              : await authController.completeDeviceCheckWithFirebase();
          if (ok) done();
        },
      ),
    );
  }

  Future<void> _verifyEmailCode() async {
    final code = _emailCodeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      RidenSnackbar.error(
        title: 'Invalid code',
        message: 'Enter the 6-digit code sent to your email.',
      );
      return;
    }
    final ok = widget.onEmailVerified != null
        ? await widget.onEmailVerified!(code)
        : await authController.completeEmailDeviceCheck(code);
    if (ok) {
      // The code field's number pad has no return key to resign through —
      // without this, it stays open over whatever this navigates to next.
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod('TextInput.hide');
      (widget.onSignedIn ?? goAfterSignIn)();
    }
  }

  Future<void> _selectEmailCode() async {
    if (_sendingEmailOtp) return;
    setState(() => _sendingEmailOtp = true);
    final sent = widget.onEmailOtpRequested != null
        ? await widget.onEmailOtpRequested!()
        : await authController.sendDeviceEmailOtp();
    if (!mounted) return;
    setState(() {
      _sendingEmailOtp = false;
      if (sent) {
        _showEmailAlternative = false;
        _selectedMfaType = 'email_otp';
        _emailOtpSent = true;
        _emailCodeController.clear();
      }
    });
  }

  Future<void> _openAccountRecovery() async {
    await Get.to(
      () => AccountRecoveryScreen(
        requestFormOnly: true,
        initialName: authController.userFullName.value,
        initialEmail: _emailAddress,
        initialPhone: _accountPhone,
        initialLicense: authController.userLicenceNumber.value,
      ),
    );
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: 20.h),
                Row(
                  children: [
                    GestureDetector(
                      key: const Key('device-check-back'),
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
                const Spacer(flex: 1),
                Text(
                  _showEmailAlternative
                      ? 'Use your registered email'
                      : _isEmailChallenge
                      ? 'Verify Your Email'
                      : 'Confirm It Is You',
                  style: AppTypography.h1(isDark ? Colors.white : Colors.black),
                ),
                SizedBox(height: 12.h),
                Text(
                  _showEmailAlternative
                      ? 'Choose email to verify this device. A 6-digit code '
                            'will be sent to the email address on your account.'
                      : _isEmailChallenge
                      ? _emailOtpSent
                            ? 'We sent a 6-digit sign-in code to $_emailDestination.'
                            : 'Send a 6-digit sign-in code to $_emailDestination.'
                      : _isPhoneChallenge && _phoneLocked
                      ? "We don't recognise this device. We will text a 6-digit "
                            'code to the phone number on your account.'
                      : _isPhoneChallenge
                      ? "We don't recognise this device. Enter the phone number on "
                            'your account and we will text you a 6-digit code.'
                      : "Choose how you'd like to verify this device.",
                  style: AppTypography.bodyMedium(
                    isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
                SizedBox(height: 24.h),
                if (_mfaTypes.length > 1 && !_phoneLocked) ...[
                  Text(
                    'Verification method',
                    style: AppTypography.bodyMedium(
                      isDark ? Colors.white : Colors.black,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Wrap(
                    spacing: 12.w,
                    children: [
                      for (final method in _mfaTypes)
                        ChoiceChip(
                          label: Text(
                            method == 'phone_otp' ? 'Text message' : 'Email',
                          ),
                          selected: _selectedMfaType == method,
                          onSelected: (_) => method == 'email_otp'
                              ? _selectEmailCode()
                              : _selectMethod(method),
                        ),
                    ],
                  ),
                  SizedBox(height: 16.h),
                ],
                if (_showEmailAlternative) ...[
                  if (_mfaTypes.contains('email_otp') &&
                      authController.pendingDeviceCheck.value?.emailAvailable ==
                          true)
                    ListTile(
                      key: const Key('device-check-email-option'),
                      leading: const Icon(Icons.email_outlined),
                      title: const Text('Use registered email'),
                      subtitle: Text('Email OTP · $_emailDestination'),
                      onTap: _sendingEmailOtp ? null : _selectEmailCode,
                    ),
                  SizedBox(height: 8.h),
                  ListTile(
                    key: const Key('device-check-phone-option'),
                    leading: const Icon(Icons.phone_outlined),
                    title: const Text('Use phone number'),
                    subtitle: const Text(
                      'Enter the phone number on your account',
                    ),
                    onTap: () => _selectMethod('phone_otp'),
                  ),
                ] else if (_isEmailChallenge)
                  CustomTextField(
                    key: const Key('device-check-email-code'),
                    label: 'Email code',
                    hintText: 'Enter 6-digit code',
                    controller: _emailCodeController,
                    keyboardType: TextInputType.number,
                  )
                else if (_isPhoneChallenge && _phoneLocked)
                  _LockedPhone(
                    masked: _accountPhoneMasked,
                    isDark: isDark,
                    showRecoveryLink: widget.showRecoveryLink,
                    emailAvailable:
                        authController
                            .pendingDeviceCheck
                            .value
                            ?.emailAvailable ??
                        false,
                    onEmailInstead: () => Get.to(
                      () => DeviceEmailCheckScreen(
                        onEmailOtpRequested: widget.onEmailOtpRequested,
                        onSignedIn: widget.onSignedIn,
                      ),
                    ),
                  )
                else if (_isPhoneChallenge)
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
                                    color: isDark ? Colors.white : Colors.black,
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
                if (_showEmailAlternative)
                  const SizedBox.shrink()
                else if (_selectedMfaType != null)
                  Obx(
                    () => CustomButton(
                      text: authController.isLoading.value
                          ? (_sendingEmailOtp
                                ? 'Sending code...'
                                : 'Verifying...')
                          : _isEmailChallenge
                          ? _emailOtpSent
                                ? 'Verify Code'
                                : _sendingEmailOtp
                                ? 'Sending code...'
                                : 'Send Code'
                          : 'Send Code',
                      isBlue: true,
                      onPressed: () {
                        if (!authController.isLoading.value) {
                          if (_isEmailChallenge) {
                            if (_emailOtpSent) {
                              _verifyEmailCode();
                            } else {
                              _selectEmailCode();
                            }
                          } else {
                            _sendPhoneCode();
                          }
                        }
                      },
                    ),
                  ),
                if (!_showEmailAlternative && _selectedMfaType == 'phone_otp')
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextButton(
                        key: const Key('device-check-try-another-way'),
                        onPressed: () =>
                            setState(() => _showEmailAlternative = true),
                        child: Text(
                          'Try another way',
                          style: AppTypography.label(const Color(0xFF7B8CFF)),
                        ),
                      ),
                      if (_phoneLocked) ...[
                        SizedBox(height: 8.h),
                        CustomButton(
                          key: const Key('device-check-contact-support'),
                          text: 'Contact support',
                          isBlue: true,
                          onPressed: _openAccountRecovery,
                        ),
                      ],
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

/// The account number, read-only: a sign-in from a new phone can only be
/// confirmed with the number already on the account.
class _LockedPhone extends StatelessWidget {
  final String masked;
  final bool isDark;
  final bool showRecoveryLink;
  final bool emailAvailable;
  final VoidCallback? onEmailInstead;

  const _LockedPhone({
    required this.masked,
    required this.isDark,
    this.showRecoveryLink = true,
    this.emailAvailable = false,
    this.onEmailInstead,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = isDark ? Colors.white : Colors.black;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Phone Number', style: AppTypography.bodyMedium(textColor)),
        SizedBox(height: 8.h),
        Container(
          key: const Key('device_check_locked_phone'),
          width: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 16.h),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.15)
                  : Colors.black.withValues(alpha: 0.12),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.lock_outline,
                size: 18.sp,
                color: isDark ? Colors.white54 : Colors.black45,
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(masked, style: AppTypography.bodyLarge(textColor)),
              ),
            ],
          ),
        ),
        if (showRecoveryLink) ...[
          SizedBox(height: 8.h),
          if (emailAvailable)
            GestureDetector(
              key: const Key('device_check_verify_by_email'),
              onTap: onEmailInstead,
              child: Text(
                'Lost this number? Verify by email instead.',
                style: AppTypography.bodySmall(
                  isDark ? Colors.white54 : Colors.black54,
                ).copyWith(decoration: TextDecoration.underline),
              ),
            )
          else
            GestureDetector(
              key: const Key('device_check_recover_account'),
              onTap: () => Get.to(() => const AccountRecoveryScreen()),
              child: Text(
                'Lost this number? Recover your account.',
                style: AppTypography.bodySmall(
                  isDark ? Colors.white54 : Colors.black54,
                ).copyWith(decoration: TextDecoration.underline),
              ),
            ),
        ],
      ],
    );
  }
}

/// "+12045551234" -> "+1 ••• ••• 1234" (same as the server's mfa_phone_hint).
String maskPhone(String phone) {
  final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length <= 4) return '•' * digits.length;
  final last4 = digits.substring(digits.length - 4);
  if (phone.startsWith('+') && digits.length > 10) {
    return '+${digits.substring(0, digits.length - 10)} ••• ••• $last4';
  }
  return '••• ••• $last4';
}

/// Splits an E.164 number into a known country and its local digits
/// (longest dial-code match; "+1" picks the first +1 country, Canada).
/// Null when [phone] isn't in E.164 form.
({Country country, String local})? splitE164(String phone) {
  if (!phone.startsWith('+')) return null;
  final digits = '+${phone.replaceAll(RegExp(r'[^0-9]'), '')}';
  Country? best;
  for (final c in CountryService.countries) {
    if (digits.startsWith(c.dialCode) &&
        (best == null || c.dialCode.length > best.dialCode.length)) {
      best = c;
    }
  }
  if (best == null) return null;
  return (country: best, local: digits.substring(best.dialCode.length));
}
