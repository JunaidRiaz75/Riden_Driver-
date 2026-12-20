// ─────────────────────────────────────────────────────────
// responsive_utils.dart
//
// Single import for all responsive helpers in Riden Driver.
// Under the hood uses flutter_screenutil (designSize: 390×844).
//
// Usage examples:
//   width:  200.w       → scales by screen width
//   height: 100.h       → scales by screen height
//   radius: 12.r        → scales proportionally
//   font:   16.sp       → scales font + respects textScaleFactor cap
//   gap:    16.verticalSpace   → SizedBox with scaled height
//   gap:    16.horizontalSpace → SizedBox with scaled width
//
// For backward compat with old context.w() / context.h() calls:
//   context.w(0.5) == 0.5 * screenWidth
//   context.scaleFont(16) == 16.sp (same result)
// ─────────────────────────────────────────────────────────

export 'package:flutter_screenutil/flutter_screenutil.dart';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

extension ResponsiveContext on BuildContext {
  double get screenHeight => ScreenUtil().screenHeight;
  double get screenWidth => ScreenUtil().screenWidth;

  /// Percentage of screen width (0.0 – 1.0)
  double w(double percentage) => screenWidth * percentage;

  /// Percentage of screen height (0.0 – 1.0)
  double h(double percentage) => screenHeight * percentage;

  /// Scale a pixel value by screen width ratio
  double scaleW(double size) => size.w;

  /// Scale a pixel value by screen height ratio
  double scaleH(double size) => size.h;

  /// Scale a font size (uses ScreenUtil sp)
  double scaleFont(double size) => size.sp;
}
