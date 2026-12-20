import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:riden_driver_app/Registration/compliance_screen.dart';
import 'package:riden_driver_app/auth/sign_in_screen.dart';
import 'package:riden_driver_app/auth/signup_area.dart';
import 'package:riden_driver_app/auth/signup_location.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/background_image.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';

/// One-time profile-completion step for a new driver without a completed
/// driver profile. Saves the legal name and gender to the driver profile,
/// then submits the city and optional live photo to
/// /auth/complete-driver-enrollment before opening Compliance.
class DriverEnrollmentScreen extends StatefulWidget {
  const DriverEnrollmentScreen({super.key});

  @override
  State<DriverEnrollmentScreen> createState() => _DriverEnrollmentScreenState();
}

class _DriverEnrollmentScreenState extends State<DriverEnrollmentScreen>
    with WidgetsBindingObserver {
  final authController = Get.find<AuthController>();
  final ImagePicker _picker = ImagePicker();
  static const _genders = ['Male', 'Female', 'Other'];
  File? _profileImage;
  String? _selectedCity;
  String? _selectedGender;
  late final TextEditingController _fullNameController;

  /// The cities with their province/state — as on Sign Up.
  SignupAreas _areas = SignupAreas.empty;
  bool _citiesLoading = true;

  /// iOS won't show its own location prompt a second time once the driver
  /// has said no — only "Open Settings" ([SignupLocationHint]) gets it back.
  bool _locationDeniedForever = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fullNameController = TextEditingController(text: _usableName());
    final gender = authController.userGender.value.trim();
    for (final option in _genders) {
      if (option.toLowerCase() == gender.toLowerCase()) {
        _selectedGender = option;
        break;
      }
    }
    _loadCities();
  }

  /// The profile's current name, or blank when there isn't a real one yet
  /// (empty, or the 'Driver' placeholder signInWithApple/signInWithGoogle
  /// fall back to when neither gave a name) — never pre-fills the field
  /// with something that isn't actually the driver's name.
  String _usableName() {
    final first = authController.userFirstName.value.trim();
    final last = authController.userLastName.value.trim();
    if (first.isEmpty || first == 'Driver') return '';
    return [first, last].where((s) => s.isNotEmpty).join(' ');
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
        _selectedCity ??= _existingCityLabel(areas);
        _citiesLoading = false;
      });
    }

    final province = await provinceFuture;
    if (!mounted || province == null) return;
    setState(() => _areas = _areas.prioritizedByProvince(province));
  }

  String? _existingCityLabel(SignupAreas areas) {
    final marketId = authController.driverMarketId.value;
    if (marketId.isNotEmpty) {
      for (final area in areas.items) {
        if (area.id == marketId) return area.label;
      }
    }

    final city = authController.userCity.value.trim().toLowerCase();
    if (city.isNotEmpty) {
      for (final area in areas.items) {
        if (area.city.trim().toLowerCase() == city ||
            area.label.trim().toLowerCase() == city) {
          return area.label;
        }
      }
    }
    return null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The driver may have just turned location on in Settings and come back.
    if (state == AppLifecycleState.resumed && _locationDeniedForever) {
      _loadCities();
    }
  }

  Future<void> _pickImage() async {
    final XFile? image = await _picker.pickImage(source: ImageSource.camera);
    if (image != null) {
      setState(() => _profileImage = File(image.path));
    }
  }

  Future<void> _submit() async {
    final fullName = _fullNameController.text.trim();
    if (fullName.isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: "Please enter your name as it appears on your driver's licence",
      );
      return;
    }
    final gender = _selectedGender;
    if (gender == null) {
      RidenSnackbar.error(title: 'Error', message: 'Please select your gender');
      return;
    }
    // The live photo is optional here: the driver can add it later (it is
    // still needed before approval).
    final picked = _areas.find(_selectedCity);
    if (picked == null) {
      RidenSnackbar.error(title: 'Error', message: signupAreaMissingMessage);
      return;
    }
    final parts = fullName.split(RegExp(r'\s+'));
    final firstName = parts.first;
    final lastName = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    final nameSaved = await authController.updateProfile(
      firstName: firstName,
      lastName: lastName,
      gender: gender,
    );
    if (!nameSaved.success) return;
    final ok = await authController.completeDriverEnrollment(
      city: picked.city,
      marketId: picked.id,
      jurisdictionId: picked.jurisdictionId,
      photo: _profileImage,
    );
    if (ok) Get.offAll(() => const ComplianceScreen());
  }

  Future<void> _signOut() async {
    await authController.logout(showSnackbar: false);
    Get.offAll(() => const SignInScreen());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _fullNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BackgroundImage(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 24.w),
            child: Column(
              children: [
                SizedBox(height: 40.h),
                Text(
                  'RIDEN',
                  style: GoogleFonts.audiowide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.2)
                        : AppColors.primaryBlue.withValues(alpha: 0.3),
                    fontSize: 40.sp,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 2,
                  ),
                ),
                SizedBox(height: 24.h),
                Text(
                  'Finish Your Driver Profile',
                  style: AppTypography.h1(isDark ? Colors.white : Colors.black),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 10.h),
                Obx(() {
                  final name = authController.userFullName.value.trim();
                  return Text(
                    '${name.isEmpty ? 'You are' : '$name, you are'} signed in '
                    'with your Riden account. Enter your name exactly as it '
                    "appears on your driver's licence, choose your gender, "
                    'and select where you will drive.',
                    style: AppTypography.bodyMedium(
                      isDark ? Colors.white70 : Colors.black87,
                    ),
                    textAlign: TextAlign.center,
                  );
                }),
                SizedBox(height: 28.h),
                GestureDetector(
                  onTap: _pickImage,
                  child: Container(
                    height: 100.h,
                    width: 100.h,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1A1642) : Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.primaryBlue.withValues(alpha: 0.5),
                        width: 2,
                      ),
                      image: _profileImage != null
                          ? DecorationImage(
                              image: FileImage(_profileImage!),
                              fit: BoxFit.cover,
                            )
                          : null,
                    ),
                    child: _profileImage == null
                        ? Center(
                            child: Icon(
                              Icons.camera_alt_outlined,
                              size: 30.sp,
                              color: AppColors.primaryBlue,
                            ),
                          )
                        : null,
                  ),
                ),
                SizedBox(height: 8.h),
                Text(
                  'Live photo (optional — you can add it later)',
                  key: const Key('enrollment-photo-optional'),
                  style: AppTypography.bodySmall(
                    isDark ? Colors.white70 : Colors.black54,
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 20.h),
                CustomTextField(
                  key: const Key('enrollment-full-name'),
                  label: 'Full Name (as shown on Your Licence)',
                  hintText: 'Enter your full legal name',
                  controller: _fullNameController,
                  keyboardType: TextInputType.name,
                ),
                SizedBox(height: 20.h),
                CustomDropdownField(
                  key: const Key('enrollment-gender'),
                  label: 'Gender',
                  hintText: 'Select Your Gender',
                  value: _selectedGender,
                  items: _genders
                      .map(
                        (gender) => DropdownMenuItem(
                          value: gender,
                          child: Text(gender),
                        ),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setState(() => _selectedGender = value),
                ),
                SizedBox(height: 20.h),
                SignupAreaField(
                  areas: _areas,
                  loading: _citiesLoading,
                  value: _selectedCity,
                  onChanged: (v) => setState(() => _selectedCity = v),
                ),
                if (_areas.find(_selectedCity)?.provinceName case final province?) ...[
                  SizedBox(height: 6.h),
                  Text(
                    'Province: $province',
                    key: const Key('enrollment-province'),
                    style: AppTypography.bodySmall(
                      isDark ? Colors.white70 : Colors.black54,
                    ),
                  ),
                ],
                if (!_citiesLoading) ...[
                  SizedBox(height: 6.h),
                  SignupLocationHint(deniedForever: _locationDeniedForever),
                ],
                SizedBox(height: 32.h),
                Obx(
                  () => CustomButton(
                    text: authController.isLoading.value
                        ? 'Saving...'
                        : 'Continue',
                    isBlue: true,
                    onPressed: () {
                      if (!authController.isLoading.value) _submit();
                    },
                  ),
                ),
                SizedBox(height: 16.h),
                TextButton(
                  onPressed: _signOut,
                  child: Text(
                    'Not now? Sign out',
                    style: AppTypography.bodyMedium(const Color(0xFF7B8CFF)),
                  ),
                ),
                SizedBox(height: 24.h),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
