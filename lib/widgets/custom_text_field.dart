import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

class CustomTextField extends StatelessWidget {
  final String? hintText;
  final String? label;
  final bool obscureText;
  final TextEditingController? controller;
  final Widget? suffixIcon;
  final Widget? prefixIcon;
  final TextInputType? keyboardType;
  final EdgeInsetsGeometry? contentPadding;
  final void Function(String)? onChanged;
  final bool readOnly;
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final TextAlign textAlign;
  final TextInputAction? textInputAction;
  final TapRegionCallback? onTapOutside;

  const CustomTextField({
    super.key,
    this.hintText,
    this.label,
    this.obscureText = false,
    this.controller,
    this.suffixIcon,
    this.prefixIcon,
    this.keyboardType,
    this.contentPadding,
    this.onChanged,
    this.readOnly = false,
    this.onTap,
    this.focusNode,
    this.textAlign = TextAlign.left,
    this.textInputAction,
    this.onTapOutside,
  });

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final labelColor = isDarkMode ? Colors.white : AppColors.textDark;
    final textColor = isDarkMode ? Colors.white : AppColors.textDark;
    final hintColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.5)
        : AppColors.textLight.withValues(alpha: 0.6);
    final borderColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.15)
        : Colors.white.withValues(alpha: 0.4);
    final bgColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.85);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Padding(
            padding: EdgeInsets.only(left: 4.w, bottom: 8.h),
            child: Text(
              label!,
              textAlign: textAlign,
              style: TextStyle(
                color: labelColor,
                fontSize: 16.sp,
                fontWeight: FontWeight.w400,
                fontFamily: 'Montserrat',
              ),
            ),
          ),
        ],
        Container(
          width: double.infinity,
          height: 50,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16.r),
            boxShadow: isDarkMode
                ? [
                    BoxShadow(
                      offset: const Offset(-2, 4),
                      blurRadius: 10.r,
                      color: const Color(0x0D919191),
                    ),
                    BoxShadow(
                      offset: const Offset(-7, 17),
                      blurRadius: 18.r,
                      color: const Color(0x0A919191),
                    ),
                    BoxShadow(
                      offset: const Offset(-15, 37),
                      blurRadius: 24.r,
                      color: const Color(0x08919191),
                    ),
                    BoxShadow(
                      offset: const Offset(-27, 66),
                      blurRadius: 29.r,
                      color: const Color(0x03919191),
                    ),
                    BoxShadow(
                      offset: Offset(-42, 103),
                      blurRadius: 31.r,
                      color: Color(0x00919191),
                    ),
                  ]
                : [
                    BoxShadow(
                      offset: const Offset(0, 2),
                      blurRadius: 8.r,
                      color: Colors.black.withValues(alpha: 0.08),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16.r),
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: isDarkMode ? 20 : 10,
                sigmaY: isDarkMode ? 20 : 10,
              ),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16.r),
                  color: bgColor,
                  border: Border.all(color: borderColor, width: 1),
                ),
                child: Stack(
                  children: [
                    // Inset shadows simulation using gradients
                    if (isDarkMode)
                      Positioned.fill(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16.r),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.white.withValues(alpha: 0.25),
                                Colors.transparent,
                                Colors.transparent,
                                Colors.white.withValues(alpha: 0.25),
                              ],
                              stops: const [0.0, 0.1, 0.9, 1.0],
                            ),
                          ),
                        ),
                      ),
                    Center(
                      child: TextField(
                        controller: controller,
                        focusNode: focusNode,
                        obscureText: obscureText,
                        keyboardType: keyboardType,
                        onChanged: onChanged,
                        readOnly: readOnly,
                        onTap: onTap,
                        textInputAction: textInputAction,
                        onTapOutside: onTapOutside,
                        textAlign: TextAlign.left,
                        textAlignVertical: TextAlignVertical.center,
                        style: TextStyle(color: textColor, fontSize: 14.sp),
                        decoration: InputDecoration(
                          hintText: hintText,
                          hintStyle: TextStyle(
                            color: hintColor,
                            fontSize: 14.sp,
                          ),
                          contentPadding:
                              contentPadding ??
                              EdgeInsets.symmetric(horizontal: 16.w),
                          border: InputBorder.none,
                          prefixIcon: prefixIcon,
                          suffixIcon: suffixIcon,
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class CustomDropdownField extends StatelessWidget {
  final String? label;
  final String? hintText;
  final dynamic value;
  final List<DropdownMenuItem<dynamic>> items;
  final void Function(dynamic)? onChanged;

  /// When set, the field opens this instead of the plain dropdown menu (used
  /// for the searchable city picker) — [onChanged]/[items] still describe
  /// the value shown and what counts as picked.
  final VoidCallback? onFieldTap;

  const CustomDropdownField({
    super.key,
    this.label,
    this.hintText,
    this.value,
    required this.items,
    this.onChanged,
    this.onFieldTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final labelColor = isDarkMode ? Colors.white : AppColors.textDark;
    final textColor = isDarkMode ? Colors.white : AppColors.textDark;
    final hintColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.5)
        : AppColors.textLight.withValues(alpha: 0.6);
    final borderColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.15)
        : Colors.white.withValues(alpha: 0.4);
    final bgColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.85);
    final dropdownBgColor = isDarkMode
        ? RidenColors.sheetBackground
        : AppColors.lightCard;
    final iconColor = isDarkMode ? Colors.white54 : AppColors.textLight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Padding(
            padding: EdgeInsets.only(left: 4.w, bottom: 8.h),
            child: Text(
              label!,
              textAlign: TextAlign.left,
              style: TextStyle(
                color: labelColor,
                fontSize: 16.sp,
                fontWeight: FontWeight.w400,
                fontFamily: 'Montserrat',
              ),
            ),
          ),
        ],
        Container(
          width: double.infinity,
          height: 50,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16.r),
            boxShadow: isDarkMode
                ? [
                    BoxShadow(
                      offset: const Offset(-2, 4),
                      blurRadius: 10.r,
                      color: const Color(0x0D919191),
                    ),
                    BoxShadow(
                      offset: const Offset(-7, 17),
                      blurRadius: 18.r,
                      color: const Color(0x0A919191),
                    ),
                    BoxShadow(
                      offset: const Offset(-15, 37),
                      blurRadius: 24.r,
                      color: const Color(0x08919191),
                    ),
                    BoxShadow(
                      offset: const Offset(-27, 66),
                      blurRadius: 29.r,
                      color: const Color(0x03919191),
                    ),
                    BoxShadow(
                      offset: Offset(-42, 103),
                      blurRadius: 31.r,
                      color: Color(0x00919191),
                    ),
                  ]
                : [
                    BoxShadow(
                      offset: const Offset(0, 2),
                      blurRadius: 8.r,
                      color: Colors.black.withValues(alpha: 0.08),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16.r),
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: isDarkMode ? 20 : 10,
                sigmaY: isDarkMode ? 20 : 10,
              ),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16.r),
                  color: bgColor,
                  border: Border.all(color: borderColor, width: 1),
                ),
                child: Stack(
                  children: [
                    if (isDarkMode)
                      Positioned.fill(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16.r),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.white.withValues(alpha: 0.25),
                                Colors.transparent,
                                Colors.transparent,
                                Colors.white.withValues(alpha: 0.25),
                              ],
                              stops: const [0.0, 0.1, 0.9, 1.0],
                            ),
                          ),
                        ),
                      ),
                    Container(
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.symmetric(horizontal: 16.w),
                      child: onFieldTap == null
                          ? DropdownButtonHideUnderline(
                              child: DropdownButton<dynamic>(
                                value: value,
                                hint: hintText != null
                                    ? Text(
                                        hintText!,
                                        style: TextStyle(
                                          color: hintColor,
                                          fontSize: 14.sp,
                                        ),
                                      )
                                    : null,
                                items: items,
                                onChanged: onChanged,
                                dropdownColor: dropdownBgColor,
                                icon: Icon(
                                  Icons.keyboard_arrow_down,
                                  color: iconColor,
                                ),
                                isExpanded: true,
                                style: TextStyle(
                                  color: textColor,
                                  fontSize: 14.sp,
                                ),
                              ),
                            )
                          : InkWell(
                              key: const Key('signupAreaField'),
                              onTap: onFieldTap,
                              child: SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        value?.toString() ?? hintText ?? '',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: value == null
                                              ? hintColor
                                              : textColor,
                                          fontSize: 14.sp,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      Icons.keyboard_arrow_down,
                                      color: iconColor,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
