import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'conic_border_painter.dart';

class CustomButton extends StatefulWidget {
  final String text;
  final VoidCallback onPressed;
  final bool isDark;
  final Widget? icon;
  final bool hasBorder;
  final bool isBlue; // New parameter for glassy blue button
  final bool isRed;
  final bool isGreen;
  final Future<bool> Function()? validateFields; // Validation callback

  const CustomButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.isDark = true,
    this.icon,
    this.hasBorder = true,
    this.isBlue = false,
    this.isRed = false,
    this.isGreen = false,
    this.validateFields,
  });

  @override
  State<CustomButton> createState() => _CustomButtonState();
}

class _CustomButtonState extends State<CustomButton> {
  bool _isPressed = false;

  Future<void> _handlePress() async {
    // If validateFields callback is provided, validate first
    if (widget.validateFields != null) {
      final isValid = await widget.validateFields!();
      if (!isValid) {
        // Fields are invalid, don't proceed
        return;
      }
    }

    // Call the onPressed callback
    widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    // If any colored glassy style is requested, use glassy builder
    if (widget.isBlue || widget.isRed || widget.isGreen) {
      return _buildGlassyButton();
    } else {
      return _buildOriginalButton();
    }
  }

  Widget _buildGlassyButton() {
    Color baseColor = widget.isRed
        ? const Color(0xFFF43636)
        : (widget.isGreen ? const Color(0xFF268D60) : const Color(0xFF7B8CFF));

    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDarkMode ? Colors.white : Colors.white;
    final shadowColors = isDarkMode
        ? [
            const Color(0x0D919191),
            const Color(0x0A919191),
            const Color(0x08919191),
            const Color(0x03919191),
            Color(0x00919191),
          ]
        : [
            Colors.black.withValues(alpha: 0.08),
            Colors.black.withValues(alpha: 0.06),
            Colors.black.withValues(alpha: 0.04),
            Colors.black.withValues(alpha: 0.02),
            Colors.black.withValues(alpha: 0.0),
          ];

    final bgColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.7);

    final borderColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.15)
        : baseColor.withValues(alpha: 0.3);

    return GestureDetector(
      onTapDown: (_) {
        setState(() {
          _isPressed = true;
        });
      },
      onTapUp: (_) {
        setState(() {
          _isPressed = false;
        });
      },
      onTapCancel: () {
        setState(() {
          _isPressed = false;
        });
      },
      onTap: _handlePress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        width: double.infinity,
        height: 50,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16.r),
          boxShadow: [
            BoxShadow(
              offset: const Offset(-2, 4),
              blurRadius: 10.r,
              color: _isPressed
                  ? baseColor.withValues(alpha: 0.3)
                  : shadowColors[0],
            ),
            BoxShadow(
              offset: const Offset(-7, 17),
              blurRadius: 18.r,
              color: _isPressed
                  ? baseColor.withValues(alpha: 0.2)
                  : shadowColors[1],
            ),
            BoxShadow(
              offset: const Offset(-15, 37),
              blurRadius: 24.r,
              color: _isPressed
                  ? baseColor.withValues(alpha: 0.15)
                  : shadowColors[2],
            ),
            BoxShadow(
              offset: const Offset(-27, 66),
              blurRadius: 29.r,
              color: _isPressed
                  ? baseColor.withValues(alpha: 0.1)
                  : shadowColors[3],
            ),
            BoxShadow(
              offset: Offset(-42, 103),
              blurRadius: 31.r,
              color: shadowColors[4],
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
                gradient: !isDarkMode && !_isPressed
                    ? LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          AppColors.lightButtonGradientStart,
                          AppColors.lightButtonGradientEnd,
                        ],
                      )
                    : null,
                color: isDarkMode || _isPressed
                    ? (_isPressed ? baseColor : bgColor)
                    : null,
                border: _isPressed
                    ? Border.all(color: baseColor, width: 2)
                    : Border.all(color: borderColor, width: 1),
              ),
              child: Stack(
                children: [
                  // Inset shadows simulation using gradients
                  if (!_isPressed && isDarkMode)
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
                  if (!_isPressed && isDarkMode)
                    Positioned.fill(
                      child: CustomPaint(painter: ConicBorderPainter()),
                    ),
                  Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (widget.icon != null) ...[
                          SizedBox(
                            width: 24.w,
                            child: Center(child: widget.icon!),
                          ),
                          SizedBox(width: 16.w),
                        ],
                        Flexible(
                          child: Text(
                            widget.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.button(
                              _isPressed ? Colors.white : textColor,
                            ).copyWith(letterSpacing: _isPressed ? 0.5 : 0),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Build original button style (for other buttons)
  Widget _buildOriginalButton() {
    return Container(
      width: double.infinity,
      height: 40,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            offset: Offset(-2, 4),
            blurRadius: 10.r,
            color: Color(0x0D919191),
          ),
          BoxShadow(
            offset: Offset(-7, 17),
            blurRadius: 18.r,
            color: Color(0x0A919191),
          ),
          BoxShadow(
            offset: Offset(-15, 37),
            blurRadius: 24.r,
            color: Color(0x08919191),
          ),
          BoxShadow(
            offset: Offset(-27, 66),
            blurRadius: 29.r,
            color: Color(0x03919191),
          ),
          BoxShadow(
            offset: Offset(-42, 103),
            blurRadius: 31.r,
            color: Color(0x00919191),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16.r),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16.r),
              color: widget.isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : Colors.white,
            ),
            child: Stack(
              children: [
                // Inset shadows simulation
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
                if (widget.hasBorder)
                  Positioned.fill(
                    child: CustomPaint(painter: ConicBorderPainter()),
                  ),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16.r),
                    onTapDown: (_) {
                      setState(() {
                        _isPressed = true;
                      });
                    },
                    onTapUp: (_) {
                      setState(() {
                        _isPressed = false;
                      });
                    },
                    onTapCancel: () {
                      setState(() {
                        _isPressed = false;
                      });
                    },
                    onTap: _handlePress,
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (widget.icon != null) ...[
                            SizedBox(
                              width: 24.w,
                              child: Center(child: widget.icon!),
                            ),
                            SizedBox(width: 16.w),
                          ],
                          Flexible(
                            child: Text(
                              widget.text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.button(
                                widget.isDark
                                    ? Colors.white
                                    : const Color(0xFF100D30),
                              ),
                            ),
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
    );
  }
}
