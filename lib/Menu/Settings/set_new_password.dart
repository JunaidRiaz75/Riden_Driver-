import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';

class SetNewPasswordSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onChangePassword;
  final VoidCallback onActionPressed;
  final String currentActionText;
  // Retained from the earlier OTP step so the driver must confirm phone
  // ownership before changing the authenticated account password.
  final String phone;
  final String otp;

  const SetNewPasswordSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onChangePassword,
    required this.onActionPressed,
    required this.currentActionText,
    required this.phone,
    required this.otp,
  });

  @override
  State<SetNewPasswordSheet> createState() => _SetNewPasswordSheetState();
}

class _SetNewPasswordSheetState extends State<SetNewPasswordSheet> {
  final TextEditingController _currentPasswordController =
      TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();
  bool _isPasswordVisible = false;
  bool _isConfirmPasswordVisible = false;
  bool _isSubmitting = false;

  Future<void> _submit() async {
    final currentPassword = _currentPasswordController.text;
    final password = _passwordController.text;
    if (currentPassword.isEmpty) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Enter your current password',
      );
      return;
    }
    if (password.length < 8) {
      RidenSnackbar.error(
        title: 'Error',
        message: 'Password must be at least 8 characters',
      );
      return;
    }
    if (password != _confirmPasswordController.text) {
      RidenSnackbar.error(title: 'Error', message: 'Passwords do not match');
      return;
    }
    setState(() => _isSubmitting = true);
    final ok = await Get.find<AuthController>().changePassword(
      currentPassword: currentPassword,
      newPassword: password,
    );
    if (!mounted) return;
    setState(() => _isSubmitting = false);
    if (ok) widget.onChangePassword();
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
                              "Set New Password",
                              style: AppTypography.h2(
                                Theme.of(context).brightness == Brightness.dark
                                    ? Colors.white
                                    : Colors.black,
                              ),
                            ),
                            SizedBox(height: 40.h),

                            CustomTextField(
                              label: "Current Password",
                              controller: _currentPasswordController,
                              hintText: "Enter your current password",
                              obscureText: true,
                            ),

                            SizedBox(height: 24.h),

                            // Password Field
                            CustomTextField(
                              label: "Password",
                              controller: _passwordController,
                              hintText: "Enter your password",
                              obscureText: !_isPasswordVisible,
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _isPasswordVisible
                                      ? Icons.visibility
                                      : Icons.visibility_off_outlined,
                                  color: Colors.white54,
                                  size: 20.sp,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _isPasswordVisible = !_isPasswordVisible;
                                  });
                                },
                              ),
                            ),

                            SizedBox(height: 24.h),

                            // Confirm Password Field
                            CustomTextField(
                              label: "Confirm Password",
                              controller: _confirmPasswordController,
                              hintText: "Retype your password",
                              obscureText: !_isConfirmPasswordVisible,
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _isConfirmPasswordVisible
                                      ? Icons.visibility
                                      : Icons.visibility_off_outlined,
                                  color: Colors.white54,
                                  size: 20.sp,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _isConfirmPasswordVisible =
                                        !_isConfirmPasswordVisible;
                                  });
                                },
                              ),
                            ),

                            SizedBox(height: 40.h),

                            // Change Password Button
                            RidenPrimaryButton(
                              text: "Change Password",
                              isLoading: _isSubmitting,
                              onTap: _submit,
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
