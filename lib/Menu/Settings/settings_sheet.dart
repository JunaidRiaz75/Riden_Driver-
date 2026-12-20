import 'package:riden_driver_app/Config/arsb_remote_flags.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/Menu/Settings/class_upgrade_setting_row.dart';
import 'package:riden_driver_app/Menu/Settings/pickup_pin_setting_row.dart';
import 'package:riden_driver_app/Menu/Settings/voice_checkin_setting_row.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/theme_preferences.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/services/app_share_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

class SettingsSheet extends StatelessWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onChangePasswordPressed;
  final VoidCallback onDocumentsPressed;
  final VoidCallback onLogoutPressed;
  final VoidCallback onDeleteAccountPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;

  const SettingsSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onChangePasswordPressed,
    required this.onDocumentsPressed,
    required this.onLogoutPressed,
    required this.onDeleteAccountPressed,
    required this.onActionPressed,
    required this.currentActionText,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: onBackPressed,
            ),
          ),
        ),

        // Bottom Sheet
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.82,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(onDismiss: onHomePressed),
                    SizedBox(height: 24.h),

                    // Header
                    Text(
                      "Settings",
                      style: AppTypography.h2(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
                    ),
                    SizedBox(height: 30.h),

                    // Scrollable Content
                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: Column(
                          children: [
                            GlassContainer(
                              radius: 24.r,
                              backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: EdgeInsets.only(left: 20.w, top: 20.h, bottom: 4.h),
                                    child: Text(
                                      "Appearance",
                                      style: AppTypography.label(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white54 : Colors.black54),
                                    ),
                                  ),
                                  const ThemePreferences(),
                                  Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 8.h),
                                    child: Divider(color: RidenColors.divider, height: 1),
                                  ),
                                  Padding(
                                    padding: EdgeInsets.only(left: 20.w, bottom: 4.h),
                                    child: Text(
                                      "Account",
                                      style: AppTypography.label(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white54 : Colors.black54),
                                    ),
                                  ),
                                  _buildSettingsItem(
                                    icon: Icons.verified_user_outlined,
                                    label: "My Documents",
                                    onTap: onDocumentsPressed,
                                    showDivider: true,
                                  ),
                                  _buildSettingsItem(
                                    icon: Icons.lock_outline,
                                    label: "Change Password",
                                    onTap: onChangePasswordPressed,
                                    showDivider: true,
                                  ),
                                  // Server-driven: no row unless the API has
                                  // /drivers/me/dispatch-preferences.
                                  const ClassUpgradeSettingRow(),
                                  // Server-driven: no row unless the API has
                                  // /drivers/me/pickup-pin.
                                  const PickupPinSettingRow(),
                                  // Ships dark: no row until the voice check-in feature is on
                                  // (build flag, or the server's client flag — which can
                                  // arrive or change while this sheet is open).
                                  ListenableBuilder(
                                    listenable: ArsbRemoteFlags.I,
                                    builder: (context, child) => FeatureFlags.arsbVoiceCheckin
                                        ? const VoiceCheckinSettingRow()
                                        : const SizedBox.shrink(),
                                  ),
                                  _buildSettingsItem(
                                    icon: Icons.share_outlined,
                                    label: "Share The App",
                                    onTap: AppShareService.shareApp,
                                    showDivider: true,
                                  ),
                                  _buildSettingsItem(
                                    icon: Icons.star_outline,
                                    label: "Rate The App",
                                    onTap: AppShareService.rateApp,
                                    showDivider: true,
                                  ),
                                  _buildSettingsItem(
                                    icon: Icons.logout_outlined,
                                    label: "Logout",
                                    onTap: onLogoutPressed,
                                    showDivider: true,
                                  ),
                                  // Apple requires in-app account deletion for any
                                  // app with sign-up (guideline 5.1.1v).
                                  _buildSettingsItem(
                                    icon: Icons.person_remove_outlined,
                                    label: "Delete Account",
                                    labelColor: Colors.redAccent,
                                    iconColor: Colors.redAccent,
                                    onTap: onDeleteAccountPressed,
                                    showDivider: false,
                                  ),
                                  SizedBox(height: 8.h),
                                ],
                              ),
                            ),
                            SizedBox(height: 30.h),
                          ],
                        ),
                      ),
                    ),

                    // Fixed Bottom Section
                    /* PersistentBottomSection(
                      onHomePressed: onHomePressed,
                      onMenuPressed: onMenuPressed,
                      onActionPressed: onActionPressed,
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

  Widget _buildSettingsItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool showDivider = true,
    Color? labelColor,
    Color? iconColor,
  }) {
    return Column(
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(24.r),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 18.h),
              child: Row(
                children: [
                  Icon(icon, color: iconColor ?? RidenColors.primaryBlue, size: 24.sp),
                  SizedBox(width: 16.w),
                  Text(
                    label,
                    style: AppTypography.bodyLarge(labelColor ?? (Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black)),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.arrow_forward_ios,
                    color: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white38 : Colors.black54,
                    size: 16.sp,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showDivider)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20.w),
            child: Divider(color: RidenColors.divider, height: 1),
          ),
      ],
    );
  }
}





