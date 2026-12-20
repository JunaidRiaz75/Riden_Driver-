import 'package:riden_driver_app/auth/signup_area.dart';
import 'package:riden_driver_app/auth/signup_location.dart';
import 'package:riden_driver_app/auth/sign_up_prefill.dart';
import 'package:riden_driver_app/auth/sign_in_screen.dart';
import 'package:riden_driver_app/auth/device_check_screen.dart';
import 'package:riden_driver_app/auth/driver_enrollment_screen.dart';
import 'package:riden_driver_app/auth/phone_verification.dart';
import 'package:riden_driver_app/auth/phone_verify_gate_screen.dart';
import 'package:riden_driver_app/Registration/compliance_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/services/country_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key, this.prefill});

  /// What the driver typed on sign-in when it found no account for it
  /// (see openSignUpIfNoAccount): filled into the email / phone fields.
  final SignUpPrefill? prefill;

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> with WidgetsBindingObserver {
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneNumberController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _referralController = TextEditingController();
  bool _obscurePassword = true;
  File? _profileImage;
  final ImagePicker _picker = ImagePicker();
  late AuthController authController;

  Country _selectedCountry = CountryService.fallback;
  String? _selectedGender;

  /// The picked city's label ("Winnipeg, MB").
  String? _selectedCity;

  /// The cities from GET /markets with their province/state (see
  /// [loadSignupAreas]). The register call sends the city as `market_id`
  /// and its province as `jurisdiction_id`, which still sets the driver's
  /// documents and licensed boundary. The market id is stashed on
  /// AuthController the moment a city is picked, for the document list.
  SignupAreas _areas = SignupAreas.empty;
  bool _citiesLoading = true;

  /// iOS won't show its own location prompt a second time once the driver
  /// has said no — only "Open Settings" ([SignupLocationHint]) gets it back.
  bool _locationDeniedForever = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    authController = Get.find<AuthController>();
    final prefill = SignUpPrefill.fromArguments(widget.prefill);
    if (prefill != null) {
      if (prefill.email != null) _emailController.text = prefill.email!;
      if (prefill.phoneNational != null) {
        _phoneNumberController.text = prefill.phoneNational!;
      }
      if (prefill.country != null) _selectedCountry = prefill.country!;
    }
    // Default the dial code to the user's local country — unless the typed
    // number carried its own, or the driver has already picked one.
    final keepCountry = prefill?.country != null;
    final initialCountry = _selectedCountry;
    CountryService.detect().then((country) {
      if (!mounted || keepCountry || _selectedCountry != initialCountry) return;
      setState(() => _selectedCountry = country);
    });
    _loadCities();
  }

  Future<void> _loadCities() async {
    final provinceFuture = SignupLocation.detectProvince();
    final near = await trySignupLocation(
      onDeniedForever: (v) {
        if (mounted) setState(() => _locationDeniedForever = v);
      },
    );
    final areas = await loadSignupAreas(near: near);
    if (mounted) {
      setState(() {
        _areas = areas;
        _citiesLoading = false;
      });
    }

    final province = await provinceFuture;
    if (!mounted || province == null) return;
    setState(() => _areas = _areas.prioritizedByProvince(province));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The driver may have just turned location on in Settings and come back.
    if (state == AppLifecycleState.resumed && _locationDeniedForever) {
      _loadCities();
    }
  }

  void _onCitySelected(String? label) {
    setState(() => _selectedCity = label);
    authController.setDriverMarketId(_areas.find(label)?.id ?? '');
  }
  // debugLog(baseUrl);

  @override
  Widget build(BuildContext context) {
    return BackgroundImage(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            // Header

            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: IntrinsicHeight(
                        child: Column(
                          children: [
                            const Spacer(flex: 2),
                            Center(
                              child: Column(
                                children: [
                                  Text(
                                    'RIDEN',
                                    style: GoogleFonts.audiowide(
                                      color:
                                          Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? Colors.white.withValues(alpha: 0.2)
                                          : AppColors.primaryBlue.withValues(
                                              alpha: 0.3,
                                            ),
                                      fontSize: 40.sp,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: 2,
                                    ),
                                  ),
                                  SizedBox(height: 36.h),

                                  // Profile Picture Upload
                                  GestureDetector(
                                    onTap: _pickImage,
                                    child: Container(
                                      key: const Key('signupAvatar'),
                                      height: 100.h,
                                      width: 100.h,
                                      decoration: BoxDecoration(
                                        color:
                                            Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? const Color(0xFF1A1642)
                                            : Colors.white,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppColors.primaryBlue
                                              .withValues(alpha: 0.5),
                                          width: 2,
                                        ),
                                        image: _profileImage != null
                                            ? DecorationImage(
                                                image: FileImage(
                                                  _profileImage!,
                                                ),
                                                fit: BoxFit.cover,
                                              )
                                            : null,
                                      ),
                                      child: _profileImage == null
                                          ? Center(
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.camera_alt_outlined,
                                                    size: 30.sp,
                                                    color: AppColors
                                                        .primaryBlue,
                                                  ),
                                                  SizedBox(height: 4.h),
                                                  Text(
                                                    'Live Photo (Optional)',
                                                    key: const Key(
                                                      'signupAvatarLabel',
                                                    ),
                                                    textAlign: TextAlign.center,
                                                    style:
                                                        AppTypography.bodySmall(
                                                          Theme.of(
                                                                    context,
                                                                  ).brightness ==
                                                                  Brightness
                                                                      .dark
                                                              ? Colors.grey
                                                              : Colors.black54,
                                                        ).copyWith(
                                                          fontSize: 10.sp,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            )
                                          : null,
                                    ),
                                  ),
                                  SizedBox(height: 6.h),
                                  Text(
                                    'Live photo (optional — you can add it later)',
                                    key: const Key('signup-photo-optional'),
                                    textAlign: TextAlign.center,
                                    style: AppTypography.bodySmall(
                                      Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? Colors.white70
                                          : Colors.black54,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(flex: 1),

                            // Form Fields
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: 24.w),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (SignUpPrefill.fromArguments(
                                        widget.prefill,
                                      )?.typed
                                      case final typed?) ...[
                                    // Not an error: say why this is sign-up.
                                    Text(
                                      "New to Riden? There's no account for "
                                      '$typed yet. Finish the details below '
                                      'to create one.',
                                      key: const Key('signUpPrefillNote'),
                                      style: AppTypography.bodyMedium(
                                        Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? Colors.white70
                                            : AppColors.textLight,
                                      ),
                                    ),
                                    SizedBox(height: 16.h),
                                  ],
                                  CustomTextField(
                                    label: 'First Name',
                                    hintText: 'Enter Your First Name',
                                    controller: _firstNameController,
                                  ),
                                  SizedBox(height: 16.h),
                                  CustomTextField(
                                    label: 'Last Name',
                                    hintText: 'Enter Your Last Name',
                                    controller: _lastNameController,
                                  ),
                                  SizedBox(height: 16.h),
                                  CustomDropdownField(
                                    label: 'Gender',
                                    hintText: 'Select Your Gender',
                                    value: _selectedGender,
                                    items: ['Male', 'Female', 'Other']
                                        .map(
                                          (g) => DropdownMenuItem(
                                            value: g,
                                            child: Text(g),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (v) =>
                                        setState(() => _selectedGender = v),
                                  ),
                                  SizedBox(height: 16.h),
                                  SignupAreaField(
                                    areas: _areas,
                                    loading: _citiesLoading,
                                    value: _selectedCity,
                                    onChanged: _onCitySelected,
                                  ),
                                  if (_areas.find(_selectedCity)?.provinceName
                                      case final province?) ...[
                                    SizedBox(height: 6.h),
                                    Text(
                                      'Province: $province',
                                      key: const Key('signup-province'),
                                      style: AppTypography.bodySmall(
                                        Theme.of(context).brightness == Brightness.dark
                                            ? Colors.white70
                                            : Colors.black54,
                                      ),
                                    ),
                                  ],
                                  if (!_citiesLoading) ...[
                                    SizedBox(height: 6.h),
                                    SignupLocationHint(
                                      deniedForever: _locationDeniedForever,
                                    ),
                                  ],
                                  SizedBox(height: 16.h),
                                  CustomTextField(
                                    label: 'Phone Number',
                                    hintText: 'Enter your phone number here',
                                    controller: _phoneNumberController,
                                    prefixIcon: SizedBox(
                                      width: 90,
                                      child: Center(
                                        child: DropdownButtonHideUnderline(
                                          child: DropdownButton<Country>(
                                            value: _selectedCountry,
                                            items: CountryService.countries.map((
                                              country,
                                            ) {
                                              return DropdownMenuItem<Country>(
                                                value: country,
                                                child: Text(
                                                  '${country.flag} ${country.dialCode}',
                                                  style: TextStyle(
                                                    color:
                                                        Theme.of(
                                                              context,
                                                            ).brightness ==
                                                            Brightness.dark
                                                        ? Colors.white
                                                        : Colors.black,
                                                    fontSize: 13.sp,
                                                  ),
                                                ),
                                              );
                                            }).toList(),
                                            onChanged: (value) => setState(() {
                                              if (value != null) {
                                                _selectedCountry = value;
                                              }
                                            }),
                                            dropdownColor:
                                                context.sheetBackground,
                                            icon: const SizedBox.shrink(),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: 16.h),
                                  CustomTextField(
                                    label: 'Email',
                                    hintText: 'Enter your email here',
                                    controller: _emailController,
                                  ),
                                  SizedBox(height: 16.h),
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
                                        color: Colors.white54,
                                        size: 20.sp,
                                      ),
                                      onPressed: () => setState(
                                        () => _obscurePassword =
                                            !_obscurePassword,
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: 16.h),
                                  CustomTextField(
                                    label: 'Confirm Password',
                                    hintText: 'Retype your password',
                                    controller: _confirmPasswordController,
                                    obscureText: _obscurePassword,
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_off_outlined
                                            : Icons.visibility_outlined,
                                        color: Colors.white54,
                                        size: 20.sp,
                                      ),
                                      onPressed: () => setState(
                                        () => _obscurePassword =
                                            !_obscurePassword,
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: 16.h),
                                  CustomTextField(
                                    key: const Key('signup-referral-code'),
                                    label: 'Referral code (optional)',
                                    hintText: 'Code from the driver who invited you',
                                    controller: _referralController,
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(height: 16.h),

                            const Spacer(flex: 2),

                            // Sign Up Button
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: 24.w),
                              child: Obx(
                                () => CustomButton(
                                  text: authController.isLoading.value
                                      ? 'Signing Up...'
                                      : 'Sign Up',
                                  isBlue: true,
                                  validateFields: _validateFields,
                                  onPressed: () {
                                    if (!authController.isLoading.value) {
                                      _handleSignUp();
                                    }
                                  },
                                ),
                              ),
                            ),

                            const Spacer(flex: 2),

                            // Footer
                            Center(
                              child: RichText(
                                text: TextSpan(
                                  text: "Already have an account? ",
                                  style: AppTypography.bodyMedium(
                                    Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.white
                                        : Colors.black,
                                  ),
                                  children: [
                                    TextSpan(
                                      text: 'Sign In',
                                      recognizer: TapGestureRecognizer()
                                        ..onTap = () =>
                                            Get.to(() => const SignInScreen()),
                                      style: AppTypography.bodyMedium(
                                        const Color(0xFF7B8CFF),
                                      ).copyWith(fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            SizedBox(height: 40.h),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleSignUp() async {
    debugLog('🚀 Sign Up Button Pressed');
    if (await _validateFields()) {
      debugLog('✅ Fields Validated, calling register...');
      bool success = await authController.register(
        firstName: _firstNameController.text.trim(),
        lastName: _lastNameController.text.trim(),
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
        passwordConfirmation: _confirmPasswordController.text.trim(),
        phone: _selectedCountry.toE164(_phoneNumberController.text),
        gender: _selectedGender ?? 'Other',
        city: _areas.find(_selectedCity)?.city,
        jurisdictionId: _areas.find(_selectedCity)?.jurisdictionId,
        marketId: _areas.find(_selectedCity)?.id,
        profileImage: _profileImage,
        referralCode: _referralController.text,
      );

      debugLog('🏁 Register Success: $success');

      if (success) {
        debugLog('➡️ Registration successful, verifying the phone...');
        await authController.setNeedsDriverOnboarding(true);
        final fullPhone = _selectedCountry.toE164(_phoneNumberController.text);
        // The mandatory phone check: texts the number just typed, tells the
        // server (POST /users/me/phone), then driver profile completion.
        // No back and no skip; the pending completion step is persisted so a
        // relaunch after verification lands on the same screen.
        Get.offAll(
          () => PhoneVerifyGateScreen(
            initialPhone: fullPhone,
            onVerified: () => Get.offAll(() => const DriverEnrollmentScreen()),
          ),
        );
      } else if (authController.pendingDeviceCheck.value != null) {
        // The account exists but signing in to it asked for the phone
        // step-up (device verification on). If the server still wants the
        // number verified after that, the phone check comes next.
        final fullPhone = _selectedCountry.toE164(_phoneNumberController.text);
        Get.off(
          () => DeviceCheckScreen(
            phone: fullPhone,
            // This driver typed the number seconds ago signing up — there is
            // no "old number" to have lost yet, so the recovery escape hatch
            // (meant for an existing account's stale number) doesn't apply.
            showRecoveryLink: false,
            onSignedIn: () => Get.offAll(
              () => authController.needsPhoneVerification.value
                  ? PhoneVerifyGateScreen(
                      initialPhone: fullPhone,
                      onVerified: () =>
                          Get.offAll(() => const ComplianceScreen()),
                    )
                  : const ComplianceScreen(),
            ),
          ),
        );
      }
    } else {
      debugLog('❌ Validation Failed');
    }
  }

  /// Validate all fields and return true if valid
  Future<bool> _validateFields() async {
    // The live photo is optional at sign-up: the driver can add it later
    // (it is still needed before approval).
    if (_firstNameController.text.isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Please enter your first name',
      );
      return false;
    }
    if (_lastNameController.text.isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Please enter your last name',
      );
      return false;
    }
    if (_selectedGender == null) {
      RidenSnackbar.error(title: 'Error', message: 'Please select your gender');
      return false;
    }
    if (_areas.find(_selectedCity) == null) {
      RidenSnackbar.error(
        title: 'Error',
        message: signupAreaMissingMessage,
      );
      return false;
    }
    if (_phoneNumberController.text.isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Please enter your phone number',
      );
      return false;
    }
    if (PhoneVerification.toE164(
          _selectedCountry,
          _phoneNumberController.text,
        ) ==
        null) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Enter a valid mobile number, including the area code.',
      );
      return false;
    }
    if (_emailController.text.isEmpty) {
      RidenSnackbar.error(title: 'Error', message: 'Please enter your email');
      return false;
    }
    if (_passwordController.text.isEmpty) {
      RidenSnackbar.error(title: 'Error', message: 'Please enter a password');
      return false;
    }
    if (_passwordController.text != _confirmPasswordController.text) {
      RidenSnackbar.error(title: 'Error', message: 'Passwords do not match');
      return false;
    }
    return true;
  }

  /// Show / hide the password fields.
  Widget _eyeToggle() => IconButton(
        icon: Icon(
          _obscurePassword
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
          color: Colors.white54,
          size: 20.sp,
        ),
        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
      );

  Future<void> _pickImage() async {
    final XFile? image = await _picker.pickImage(source: ImageSource.camera);
    if (image != null) {
      setState(() {
        _profileImage = File(image.path);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneNumberController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _referralController.dispose();
    super.dispose();
  }
}
