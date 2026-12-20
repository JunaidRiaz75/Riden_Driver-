import 'package:flutter/material.dart';

extension ThemeExtension on BuildContext {
  Color get bgColor => Theme.of(this).scaffoldBackgroundColor;
  
  Color get primaryColor => Theme.of(this).primaryColor;
  
  Color get textColor => Theme.of(this).textTheme.bodyLarge?.color ?? Colors.white;
  
  Color get textSecondary => Theme.of(this).textTheme.bodyMedium?.color ?? Colors.grey;

  // Add more convenient getters as needed!
}
