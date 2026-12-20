import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/country_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';

class ChangePasswordSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  // Fires after Firebase has sent the live SMS OTP, with the full phone
  // number so the next steps can complete the reset with it.
  final void Function(String phone) onSendCode;
  final VoidCallback onActionPressed;
  final String currentActionText;

  const ChangePasswordSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onSendCode,
    required this.onActionPressed,
    required this.currentActionText,
  });

  @override
  State<ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends State<ChangePasswordSheet> {
  final TextEditingController _phoneController = TextEditingController();
  // Auto-detected the same way as the signup screen (GPS if already granted,
  // else device locale/region, else Canada).
  Country _selectedCountry = CountryService.fallback;
  bool _isSending = false;

  @override
  void initState() {
    super.initState();
    CountryService.detect().then((country) {
      if (mounted) setState(() => _selectedCountry = country);
    });
  }

  Future<void> _sendCode() async {
    final phone = _phoneController.text.trim();
    if (phone.isEmpty || _isSending) {
      return;
    }
    final fullPhone = _selectedCountry.toE164(phone);
    var movedToVerification = false;
    setState(() => _isSending = true);
    await Get.find<AuthController>().sendFirebaseOtp(
      fullPhone,
      onAutoVerified: () {
        if (mounted && !movedToVerification) {
          movedToVerification = true;
          widget.onSendCode(fullPhone);
        }
      },
    );
    if (mounted) {
      setState(() => _isSending = false);
      // codeSent is the normal path. Auto-verification already navigates via
      // the callback above.
      if (!movedToVerification &&
          Get.find<AuthController>().verificationId.value.isNotEmpty) {
        movedToVerification = true;
        widget.onSendCode(fullPhone);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30,
          left: 0,
          right: 0,
          child: SafeArea(child: RidenTopBar(onBack: widget.onBackPressed)),
        ),

        // Draggable Sheet
        // Standardized Responsive Sheet Overlay
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: CustomPaint(
              painter: ConicBorderPainter(
                radius: 30,
                onlyTop: true,
                lightMode: Theme.of(context).brightness != Brightness.dark,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: context.sheetBackground,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(30.r),
                    topRight: Radius.circular(30.r),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(onDismiss: widget.onHomePressed),

                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 24.h, 20.w, 0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Header
                            Center(
                              child: Text(
                                "Change Password",
                                style: AppTypography.h2(
                                  Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white
                                      : Colors.black,
                                ),
                              ),
                            ),
                            SizedBox(height: 20.h),

                            // Content Section
                            // Phone Number
                            CustomTextField(
                              label: "Phone Number",
                              controller: _phoneController,
                              hintText: "Enter your phone number",
                              keyboardType: TextInputType.phone,
                              prefixIcon: PopupMenuButton<Country>(
                                offset: const Offset(0, 50),
                                onSelected: (Country country) {
                                  setState(() => _selectedCountry = country);
                                },
                                itemBuilder: (BuildContext context) {
                                  return CountryService.countries.map((
                                    country,
                                  ) {
                                    return PopupMenuItem<Country>(
                                      value: country,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Image.network(
                                            'https://flagcdn.com/w40/${country.iso.toLowerCase()}.png',
                                            width: 24,
                                            errorBuilder:
                                                (context, error, stackTrace) =>
                                                    Icon(
                                                      Icons.flag,
                                                      size: 18.sp,
                                                      color: Colors.white54,
                                                    ),
                                          ),
                                          SizedBox(width: 10.w),
                                          Text(
                                            "${country.name} (${country.dialCode})",
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList();
                                },
                                child: SizedBox(
                                  width: 115,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(width: 8.w),
                                      Image.network(
                                        'https://flagcdn.com/w40/${_selectedCountry.iso.toLowerCase()}.png',
                                        width: 22,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                Icon(
                                                  Icons.flag,
                                                  size: 16.sp,
                                                  color: Colors.white54,
                                                ),
                                      ),
                                      Icon(
                                        Icons.keyboard_arrow_down,
                                        color: Colors.white54,
                                        size: 18.sp,
                                      ),
                                      SizedBox(width: 4.w),
                                      Container(
                                        width: 1,
                                        height: 20,
                                        color: Colors.white24,
                                      ),
                                      SizedBox(width: 6.w),
                                      Text(
                                        _selectedCountry.dialCode,
                                        style: TextStyle(
                                          color:
                                              Theme.of(context).brightness ==
                                                  Brightness.dark
                                              ? Colors.white
                                              : Colors.black,
                                          fontSize: 13.sp,
                                        ),
                                      ),
                                      SizedBox(width: 4.w),
                                    ],
                                  ),
                                ),
                              ),
                            ),

                            SizedBox(height: 20.h),

                            // Send Code Button
                            RidenPrimaryButton(
                              text: "Send Code",
                              isLoading: _isSending,
                              onTap: _sendCode,
                            ),
                            SizedBox(height: 24.h),
                          ],
                        ),
                      ),
                    ),

                    // Constant Fixed Bottom Section
                    /* PersistentBottomSection(
                      onHomePressed: widget.onHomePressed,
                      onMenuPressed: widget.onMenuPressed,
                      onActionPressed: widget.onActionPressed,
                      actionText: 'You are online now',
                      isMenuActive: true,
                    ), */
                  ],
                ),
              ),
            )),
          ),
        ),
      ],
    );
  }
}

class VerificationSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  // The backend only checks this code as part of the final reset-password
  // call (there's no standalone verify endpoint), so this just collects the
  // 6 digits and hands them up once all are filled in.
  final Future<void> Function(String otp) onVerify;
  final VoidCallback onActionPressed;
  final String currentActionText;

  const VerificationSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onVerify,
    required this.onActionPressed,
    required this.currentActionText,
  });

  @override
  State<VerificationSheet> createState() => _VerificationSheetState();
}

class _VerificationSheetState extends State<VerificationSheet> {
  final List<TextEditingController> _controllers = List.generate(
    6,
    (index) => TextEditingController(),
  );
  final List<FocusNode> _focusNodes = List.generate(6, (index) => FocusNode());

  Future<void> _submit() async {
    final otp = _controllers.map((c) => c.text).join();
    if (otp.length != 6) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Please enter the full 6-digit code',
      );
      return;
    }
    await widget.onVerify(otp);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30,
          left: 0,
          right: 0,
          child: SafeArea(child: RidenTopBar(onBack: widget.onBackPressed)),
        ),

        // Draggable Sheet
        // Standardized Responsive Sheet Overlay
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: CustomPaint(
              painter: ConicBorderPainter(
                radius: 30,
                onlyTop: true,
                lightMode: Theme.of(context).brightness != Brightness.dark,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: context.sheetBackground,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(30.r),
                    topRight: Radius.circular(30.r),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(onDismiss: widget.onHomePressed),

                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 24.h, 20.w, 0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Header
                            Text(
                              "Verification",
                              style: AppTypography.h2(
                                Theme.of(context).brightness == Brightness.dark
                                    ? Colors.white
                                    : Colors.black,
                              ),
                            ),
                            SizedBox(height: 40.h),

                            Text(
                              "Enter the 6-digit code sent to your phone",
                              textAlign: TextAlign.center,
                              style: AppTypography.bodyMedium(
                                Theme.of(context).brightness == Brightness.dark
                                    ? Colors.white70
                                    : Colors.black87,
                              ),
                            ),
                            SizedBox(height: 30.h),

                            // Verification Code Inputs
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: List.generate(6, (index) {
                                return SizedBox(
                                  width: 50.w,
                                  height: 54.h,
                                  child: TextField(
                                    controller: _controllers[index],
                                    focusNode: _focusNodes[index],
                                    textAlign: TextAlign.center,
                                    keyboardType: TextInputType.number,
                                    maxLength: 1,
                                    style: AppTypography.priceLarge(
                                      Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? Colors.white
                                          : Colors.black,
                                    ),
                                    decoration: InputDecoration(
                                      counterText: "",
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(
                                          12.r,
                                        ),
                                        borderSide: BorderSide(
                                          color: RidenColors.divider,
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(
                                          12.r,
                                        ),
                                        borderSide: const BorderSide(
                                          color: RidenColors.primaryBlue,
                                          width: 2,
                                        ),
                                      ),
                                      fillColor:
                                          Theme.of(Get.context!).brightness ==
                                              Brightness.dark
                                          ? RidenColors.containerGray
                                                .withValues(alpha: 0.4)
                                          : const Color(0xFFF0F0F0),
                                      filled: true,
                                    ),
                                    onChanged: (value) {
                                      if (value.isNotEmpty && index < 5) {
                                        _focusNodes[index + 1].requestFocus();
                                      } else if (value.isEmpty && index > 0) {
                                        _focusNodes[index - 1].requestFocus();
                                      }
                                    },
                                  ),
                                );
                              }),
                            ),

                            SizedBox(height: 20.h),

                            // Verify Button
                            RidenPrimaryButton(text: "Verify", onTap: _submit),
                            SizedBox(height: 24.h),
                          ],
                        ),
                      ),
                    ),

                    // Constant Fixed Bottom Section
                    /* PersistentBottomSection(
                      onHomePressed: widget.onHomePressed,
                      onMenuPressed: widget.onMenuPressed,
                      onActionPressed: widget.onActionPressed,
                      actionText: 'You are online now',
                      isMenuActive: true,
                    ), */
                  ],
                ),
              ),
            )),
          ),
        ),
      ],
    );
  }
}
