import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/theme/theme_controller.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

class ThemePreferences extends StatefulWidget {
  const ThemePreferences({super.key});

  @override
  State<ThemePreferences> createState() => _ThemePreferencesState();
}

class _ThemePreferencesState extends State<ThemePreferences> {
  late ThemeController themeController;

  @override
  void initState() {
    super.initState();
    themeController = Get.find<ThemeController>();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final mode = themeController.themeMode.value;
      // Dark Theme / Light Theme (manual override) are hidden — the app
      // always follows the phone's own Light/Dark Mode setting now
      // (2026-11-29). Only the one row stays, confirming that.
      return Column(
        children: [
          _buildThemeButton(
            icon: Icons.smartphone,
            label: "Match Phone Setting",
            isSelected: mode == ThemeMode.system,
            onTap: () {
              themeController.disableTimeBasedTheme();
              themeController.setSystem();
            },
            showDivider: false,
          ),
        ],
      );
    });
  }

  Widget _buildThemeButton({
    required IconData icon,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    bool showDivider = true,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
          child: Row(
            children: [
              Icon(
                icon,
                color: isSelected ? RidenColors.accentCyan : RidenColors.primaryBlue,
                size: 24.sp,
              ),
              SizedBox(width: 16.w),
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.bodyLarge(
                    isSelected ? RidenColors.accentCyan : (Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
                  ).copyWith(fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500),
                ),
              ),
              if (isSelected)
                Icon(
                  Icons.check_circle,
                  color: RidenColors.accentCyan,
                  size: 20.sp,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
