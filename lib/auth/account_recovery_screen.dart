import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/services/account_recovery_service.dart';
import 'package:riden_driver_app/services/country_service.dart';
import 'package:riden_driver_app/services/phone_verify_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';

enum _RecoveryStage {
  emailEntry,
  emailCode,
  phoneChoice,
  phoneEntry,
  phoneCode,
  requestForm,
  done,
}

/// Pre-login recovery for a driver locked out of their account's phone
/// and/or email, reached from Sign In's "Can't access your phone or email?"
/// (and the dead-end text on the new-device check). Tries email OTP first
/// (the only thing the backend currently issues a recovery_token from),
/// optionally also phone OTP on a secondary Firebase app so it never
/// touches whatever session this device already has, then always ends at a
/// human-reviewed request — with whichever recovery_token verification
/// managed to establish, or none at all if neither worked.
class AccountRecoveryScreen extends StatefulWidget {
  const AccountRecoveryScreen({
    super.key,
    this.requestFormOnly = false,
    this.initialName = '',
    this.initialEmail = '',
    this.initialPhone = '',
    this.initialLicense = '',
  });

  /// Opens on the request form: the driver already said that neither the
  /// phone nor the email is reachable, so there is nothing left to verify.
  final bool requestFormOnly;
  final String initialName;
  final String initialEmail;
  final String initialPhone;
  final String initialLicense;

  @override
  State<AccountRecoveryScreen> createState() => _AccountRecoveryScreenState();
}

class _AccountRecoveryScreenState extends State<AccountRecoveryScreen> {
  late _RecoveryStage _stage = widget.requestFormOnly
      ? _RecoveryStage.requestForm
      : _RecoveryStage.emailEntry;
  bool _loading = false;

  final _emailController = TextEditingController();
  final _emailCodeController = TextEditingController();
  final _phoneController = TextEditingController();
  final _phoneCodeController = TextEditingController();
  final _nameController = TextEditingController();
  final _licenseController = TextEditingController();
  final _noteController = TextEditingController();

  Country _country = CountryService.fallback;
  final _phoneVerifier = FirebasePhoneSmsVerifier();

  /// Carried from whichever verification succeeded (email, then optionally
  /// refreshed by phone); stays null the whole flow if neither worked — the
  /// request form still submits without it.
  String? _recoveryToken;

  @override
  void initState() {
    super.initState();
    _nameController.text = widget.initialName;
    _emailController.text = widget.initialEmail;
    _licenseController.text = widget.initialLicense;
    final phone = widget.initialPhone.trim();
    if (RegExp(r'^\+[1-9]\d{6,14}$').hasMatch(phone)) {
      final matches =
          CountryService.countries
              .where((country) => phone.startsWith(country.dialCode))
              .toList()
            ..sort((a, b) => b.dialCode.length.compareTo(a.dialCode.length));
      if (matches.isNotEmpty) {
        _country = matches.first;
        _phoneController.text = phone.substring(_country.dialCode.length);
      }
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _emailCodeController.dispose();
    _phoneController.dispose();
    _phoneCodeController.dispose();
    _nameController.dispose();
    _licenseController.dispose();
    _noteController.dispose();
    unawaited(_phoneVerifier.signOut());
    super.dispose();
  }

  /// FocusScope.unfocus() alone leaves iOS's phone pad on screen (it doesn't
  /// have a return key to resign through) — also telling the platform
  /// directly to hide the keyboard closes it the same way the other
  /// keyboards already do.
  void _dismissKeyboard() {
    FocusScope.of(context).unfocus();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
  }

  Future<void> _sendEmailCode() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Enter a valid email address',
      );
      return;
    }
    setState(() => _loading = true);
    final result = await sendRecoveryEmailOtp(email);
    if (!mounted) return;
    setState(() => _loading = false);
    if (result.ok) {
      setState(() => _stage = _RecoveryStage.emailCode);
    } else {
      RidenSnackbar.error(
        title: 'Error',
        message: result.message ?? 'Could not send the code',
      );
    }
  }

  Future<void> _verifyEmailCode() async {
    final code = _emailCodeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      RidenSnackbar.error(
        title: 'Invalid code',
        message: 'Enter the 6-digit code sent to your email',
      );
      return;
    }
    setState(() => _loading = true);
    final result = await verifyRecoveryEmailOtp(
      _emailController.text.trim(),
      code,
    );
    if (!mounted) return;
    setState(() => _loading = false);
    if (result.ok && result.token != null) {
      _recoveryToken = result.token!.token;
      setState(() => _stage = _RecoveryStage.phoneChoice);
    } else {
      RidenSnackbar.error(
        title: 'Error',
        message: result.message ?? 'That code is not right',
      );
    }
  }

  Future<void> _sendPhoneCode() async {
    final raw = _phoneController.text.trim();
    if (raw.isEmpty) {
      RidenSnackbar.error(title: 'Error', message: 'Enter your phone number');
      return;
    }
    setState(() => _loading = true);
    await _phoneVerifier.sendCode(
      _country.toE164(raw),
      onCodeSent: () {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _stage = _RecoveryStage.phoneCode;
        });
      },
      onAutoVerified: (idToken) =>
          unawaited(_finishPhoneVerify(_country.toE164(raw), idToken)),
      onFailed: (error) {
        if (!mounted) return;
        setState(() => _loading = false);
        RidenSnackbar.error(title: 'Error', message: error.message);
      },
    );
  }

  Future<void> _verifyPhoneCode() async {
    final code = _phoneCodeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      RidenSnackbar.error(
        title: 'Invalid code',
        message: 'Enter the 6-digit code sent to your phone',
      );
      return;
    }
    setState(() => _loading = true);
    try {
      final idToken = await _phoneVerifier.confirmCode(code);
      await _finishPhoneVerify(
        _country.toE164(_phoneController.text.trim()),
        idToken,
      );
    } on PhoneSmsError catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      RidenSnackbar.error(title: 'Error', message: e.message);
    }
  }

  Future<void> _finishPhoneVerify(String phone, String idToken) async {
    final token = _recoveryToken;
    if (token == null) {
      // Shouldn't happen — phone verify is only ever offered after email —
      // but don't strand the driver on a dead button if it somehow does.
      if (!mounted) return;
      setState(() => _loading = false);
      RidenSnackbar.error(title: 'Error', message: 'Verify your email first.');
      return;
    }
    final result = await verifyRecoveryPhone(
      recoveryToken: token,
      phone: phone,
      idToken: idToken,
    );
    if (!mounted) return;
    setState(() => _loading = false);
    if (result.ok && result.token != null) {
      _recoveryToken = result.token!.token;
      setState(() => _stage = _RecoveryStage.requestForm);
    } else {
      RidenSnackbar.error(
        title: 'Error',
        message: result.message ?? 'Could not verify that number',
      );
    }
  }

  void _skipToRequestForm() {
    setState(() => _stage = _RecoveryStage.requestForm);
  }

  void _skipEmailEntirely() {
    _recoveryToken = null;
    setState(() => _stage = _RecoveryStage.requestForm);
  }

  Future<void> _submitRequest() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final phone = _phoneController.text.trim();
    final license = _licenseController.text.trim();
    if (name.isEmpty || email.isEmpty || phone.isEmpty || license.isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Please fill in all required fields',
      );
      return;
    }
    setState(() => _loading = true);
    final result = await submitRecoveryRequest(
      recoveryToken: _recoveryToken,
      name: name,
      email: email,
      phone: _country.toE164(phone),
      licenseNumber: license,
      note: _noteController.text.trim(),
    );
    if (!mounted) return;
    setState(() => _loading = false);
    if (result.ok) {
      setState(() => _stage = _RecoveryStage.done);
    } else {
      RidenSnackbar.error(
        title: 'Error',
        message: result.message ?? 'Could not submit your request',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BackgroundImage(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          // The number pad / phone pad keyboards have no return key of their
          // own on iOS — tapping anywhere outside a field dismisses whatever
          // keyboard is open, the same way most screens already behave.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _dismissKeyboard,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(24.w, 0, 24.w, 48.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: 20.h),
                  GestureDetector(
                    key: const Key('account-recovery-back'),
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
                  SizedBox(height: 24.h),
                  Text(
                    'Account Recovery',
                    style: AppTypography.h1(
                      isDark ? Colors.white : Colors.black,
                    ),
                  ),
                  SizedBox(height: 12.h),
                  ..._stageContent(isDark),
                  SizedBox(height: 24.h),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _stageContent(bool isDark) {
    switch (_stage) {
      case _RecoveryStage.emailEntry:
        return [
          Text(
            "Enter the email on your account. We'll send you a 6-digit code to confirm it's you.",
            style: AppTypography.bodyMedium(
              isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          SizedBox(height: 24.h),
          CustomTextField(
            label: 'Email',
            hintText: 'Enter your account email',
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => _dismissKeyboard(),
          ),
          SizedBox(height: 24.h),
          _primaryButton('Send Code', _sendEmailCode),
          SizedBox(height: 16.h),
          _skipLink("Can't access this email either?", _skipEmailEntirely),
        ];
      case _RecoveryStage.emailCode:
        return [
          Text(
            'Enter the 6-digit code we emailed to ${_emailController.text.trim()}.',
            style: AppTypography.bodyMedium(
              isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          SizedBox(height: 24.h),
          CustomTextField(
            label: 'Email code',
            hintText: 'Enter 6-digit code',
            controller: _emailCodeController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => _dismissKeyboard(),
          ),
          SizedBox(height: 24.h),
          _primaryButton('Verify', _verifyEmailCode),
        ];
      case _RecoveryStage.phoneChoice:
        return [
          Text(
            'Email confirmed. Want to also verify your phone? It speeds up your review, but is optional.',
            style: AppTypography.bodyMedium(
              isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          SizedBox(height: 24.h),
          _primaryButton(
            'Verify my phone',
            () => setState(() => _stage = _RecoveryStage.phoneEntry),
          ),
          SizedBox(height: 16.h),
          _skipLink('Skip, continue without it', _skipToRequestForm),
        ];
      case _RecoveryStage.phoneEntry:
        return [
          Text(
            'Enter the phone number on your account.',
            style: AppTypography.bodyMedium(
              isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          SizedBox(height: 24.h),
          CustomTextField(
            label: 'Phone Number',
            hintText: 'Enter your phone number',
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            prefixIcon: _countryDropdown(isDark),
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => _dismissKeyboard(),
          ),
          SizedBox(height: 24.h),
          _primaryButton('Send Code', _sendPhoneCode),
        ];
      case _RecoveryStage.phoneCode:
        return [
          Text(
            'Enter the 6-digit code we texted you.',
            style: AppTypography.bodyMedium(
              isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          SizedBox(height: 24.h),
          CustomTextField(
            label: 'Phone code',
            hintText: 'Enter 6-digit code',
            controller: _phoneCodeController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => _dismissKeyboard(),
          ),
          SizedBox(height: 24.h),
          _primaryButton('Verify', _verifyPhoneCode),
        ];
      case _RecoveryStage.requestForm:
        return [
          Text(
            _recoveryToken != null
                ? 'Almost done — confirm your details so our support team can restore your access.'
                : "We couldn't verify you automatically. Fill this in and our support team will review it manually.",
            style: AppTypography.bodyMedium(
              isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          SizedBox(height: 24.h),
          CustomTextField(
            key: const Key('account-recovery-name'),
            label: 'Full Name',
            hintText: "Enter your name as it's on your licence",
            controller: _nameController,
            textInputAction: TextInputAction.next,
            onTapOutside: (_) => _dismissKeyboard(),
          ),
          SizedBox(height: 16.h),
          CustomTextField(
            key: const Key('account-recovery-email'),
            label: 'Email',
            hintText: 'Enter your email',
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            onTapOutside: (_) => _dismissKeyboard(),
          ),
          SizedBox(height: 16.h),
          CustomTextField(
            key: const Key('account-recovery-phone'),
            label: 'Phone Number',
            hintText: 'Enter your phone number',
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            prefixIcon: _countryDropdown(isDark),
            textInputAction: TextInputAction.next,
            onTapOutside: (_) => _dismissKeyboard(),
          ),
          SizedBox(height: 16.h),
          CustomTextField(
            key: const Key('account-recovery-license'),
            label: 'Driving Licence Number',
            hintText: 'Enter your licence number',
            controller: _licenseController,
            textInputAction: TextInputAction.next,
            onTapOutside: (_) => _dismissKeyboard(),
          ),
          SizedBox(height: 16.h),
          CustomTextField(
            key: const Key('account-recovery-note'),
            label: 'Note (optional)',
            hintText: 'Anything else support should know',
            controller: _noteController,
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => _dismissKeyboard(),
          ),
          SizedBox(height: 24.h),
          _primaryButton('Submit', _submitRequest),
        ];
      case _RecoveryStage.done:
        return [
          Text(
            'Your request has been submitted. Our support team will review it and contact you.',
            style: AppTypography.bodyMedium(
              isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          SizedBox(height: 24.h),
          _primaryButton('Back to Sign In', () => Get.back()),
        ];
    }
  }

  Widget _primaryButton(String text, VoidCallback onTap) {
    return CustomButton(
      text: _loading ? 'Please wait...' : text,
      isBlue: true,
      onPressed: _loading ? () {} : onTap,
    );
  }

  Widget _skipLink(String text, VoidCallback onTap) {
    return Center(
      child: GestureDetector(
        onTap: _loading ? null : onTap,
        child: Text(
          text,
          style: AppTypography.bodyMedium(AppColors.primaryBlue),
        ),
      ),
    );
  }

  Widget _countryDropdown(bool isDark) {
    return SizedBox(
      width: 90,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<Country>(
              value: _country,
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
                if (value != null) _country = value;
              }),
              dropdownColor: isDark ? const Color(0xFF100D30) : Colors.white,
              icon: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}
