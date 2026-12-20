import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

class BackgroundImage extends StatelessWidget {
  final Widget child;
  const BackgroundImage({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;

    return Container(
      color: isDarkMode ? Colors.black : AppColors.lightBackground,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Show appropriate background based on theme
          if (isDarkMode)
            Image.asset(
              'assets/images/background.png',
              fit: BoxFit.cover,
            )
          else
            // Try to load light theme background image, fallback to gradient
            _buildLightThemeBackground(),
          child,
        ],
      ),
    );
  }

  Widget _buildLightThemeBackground() {
    // Try to load lightBG.png if it exists, otherwise use gradient
    return Stack(
      fit: StackFit.expand,
      children: [
        // First try to load the light background image
        Image.asset(
          'assets/images/lightBG.png',
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            // Fallback to gradient if image doesn't exist
            return const RidenLightBackground();
          },
        ),
      ],
    );
  }
}
