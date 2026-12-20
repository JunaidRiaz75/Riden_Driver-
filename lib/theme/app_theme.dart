import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

class AppTheme {
  // Light Theme Definition (Evening/White Theme)
  static ThemeData get lightTheme {
    return ThemeData(
      brightness: Brightness.light,
      primaryColor: AppColors.primaryRed,
      scaffoldBackgroundColor: AppColors.lightBackground,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textDark,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: AppColors.lightCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(
            color: AppColors.lightBorder,
            width: 1,
          ),
        ),
        shadowColor: AppColors.shadowColor,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: AppColors.lightSheetBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(30),
            topRight: Radius.circular(30),
          ),
        ),
        elevation: 8,
        surfaceTintColor: Colors.transparent,
      ),
      textTheme: TextTheme(
        headlineLarge: const TextStyle(
          color: AppColors.textDark,
          fontWeight: FontWeight.bold,
        ),
        headlineMedium: const TextStyle(
          color: AppColors.textDark,
          fontWeight: FontWeight.bold,
        ),
        titleLarge: const TextStyle(
          color: AppColors.textDark,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: const TextStyle(
          color: AppColors.textDark,
          fontSize: 16,
        ),
        bodyMedium: const TextStyle(
          color: AppColors.textLight,
          fontSize: 14,
        ),
        bodySmall: TextStyle(
          color: AppColors.textDark.withValues(alpha: 0.6),
          fontSize: 12,
        ),
      ),
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.primaryRed,
        brightness: Brightness.light,
        surface: AppColors.lightCard,
        surfaceTint: Colors.transparent,
      ),
      dividerColor: AppColors.divider,
      useMaterial3: true,
    );
  }

  // Dark Theme Definition (Morning/Dark Theme)
  static ThemeData get darkTheme {
    return ThemeData(
      brightness: Brightness.dark,
      primaryColor: AppColorsDark.primaryRed,
      scaffoldBackgroundColor: RidenColors.backgroundBase,
      appBarTheme: const AppBarTheme(
        backgroundColor: RidenColors.backgroundBase,
        foregroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: RidenColors.sheetBackground,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: RidenColors.glassBorder,
            width: 1,
          ),
        ),
        shadowColor: RidenColors.shadowDark,
      ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
        headlineMedium: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
        titleLarge: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: TextStyle(
          color: AppColorsDark.textDark,
          fontSize: 16,
        ),
        bodyMedium: TextStyle(
          color: RidenColors.textSecondary,
          fontSize: 14,
        ),
        bodySmall: TextStyle(
          color: RidenColors.textHint,
          fontSize: 12,
        ),
      ),
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColorsDark.primaryRed,
        brightness: Brightness.dark,
        surface: RidenColors.sheetBackground,
        surfaceTint: Colors.transparent,
      ),
      dividerColor: RidenColors.divider,
      useMaterial3: true,
    );
  }
}
