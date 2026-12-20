import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'glass_container.dart';

class GreetingCard extends StatefulWidget {
  final String name;

  const GreetingCard({super.key, required this.name});

  @override
  State<GreetingCard> createState() => _GreetingCardState();
}

class _GreetingCardState extends State<GreetingCard> {
  // The offline screen is rebuilt from scratch (a new GreetingCard, a new
  // State, a new initState) every time the driver returns to it — after a
  // ride, after closing a menu, etc. Without this, the "show then fade"
  // animation below replayed on every single one of those returns instead
  // of only the first time this app run reaches the offline screen.
  static bool _hasShownThisSession = false;

  bool _isVisible = true;

  @override
  void initState() {
    super.initState();
    if (_hasShownThisSession) {
      _isVisible = false;
      return;
    }
    _hasShownThisSession = true;
    // Wait for 5 seconds before starting the fade-out
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _isVisible = false;
        });
      }
    });
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) {
      return 'Good Morning';
    } else if (hour >= 12 && hour < 17) {
      return 'Good Afternoon';
    } else {
      return 'Good Evening';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    return AnimatedOpacity(
      duration: const Duration(seconds: 2), // The 5-second transition fade
      opacity: _isVisible ? 1.0 : 0.0,
      curve: Curves.easeInOut,
      child: GlassContainer(
        radius: 24,
        // Dark: an indigo glass (the icon's family); light keeps the frosted white.
        backgroundColor: isDarkMode ? const Color(0x99262260) : const Color(0x80F0F0F0),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 15.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      _getGreeting(),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: AppTypography.bodySmall(
                        isDarkMode
                            ? Colors.white.withValues(alpha: 0.9)
                            : AppColors.textDark.withValues(alpha: 0.8),
                      ),
                    ),
                  ),
                  SizedBox(width: 4.w),
                  Text('👋', style: TextStyle(fontSize: 16.sp)),
                ],
              ),
              SizedBox(height: 5.h),
              Flexible(
                child: Text(
                  widget.name,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: AppTypography.h1(
                    isDarkMode ? Colors.white : AppColors.textDark,
                  ).copyWith(fontSize: 24),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
