import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/main_action_button.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';

class PersistentBottomSection extends StatelessWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onActionPressed;
  final String actionText;
  final bool isOnline;
  final bool isHomeActive;
  final bool isMenuActive;

  const PersistentBottomSection({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onActionPressed,
    this.actionText = "You are online now",
    this.isOnline = true,
    this.isHomeActive = false,
    this.isMenuActive = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 100,
      padding: EdgeInsets.fromLTRB(15, 10, 15, 10),
      decoration: BoxDecoration(
        color: context.sheetBackground,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 20.r,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: Row(
        children: [
          _buildCircleButton(
            icon: Icons.home_rounded,
            onTap: onHomePressed,
            isActive: isHomeActive,
            isHidden: isMenuActive,
          ),
          SizedBox(width: 10.w),
          Expanded(child: MainActionButton(
            text: actionText,
            onTap: onActionPressed,
            isMoving: isOnline,
          )),
          SizedBox(width: 10.w),  
          _buildCircleButton(
            icon: Icons.list_rounded,
            onTap: onMenuPressed,
            isActive: isMenuActive,
            isHidden: isHomeActive,
          ),
        ],
      ),
    );
  }

  Widget _buildCircleButton({
    required IconData icon,
    required VoidCallback onTap,
    bool isActive = false,
    bool isHidden = false,
  }) {
    void onTapWithFeedback() {
      HapticFeedback.mediumImpact();
      onTap();
    }

    if (isHidden) {
      return GestureDetector(
        onTap: onTapWithFeedback,
        child: GlassContainer(
          width: 48,
          height: 48,
          radius: 24,
          backgroundColor: Colors.white.withValues(alpha: 0.1),
          borderColor: RidenColors.divider,
          child: Icon(
            icon,
            color: RidenColors.primaryBlue.withValues(alpha: 0.3),
            size: 28.sp,
          ),
        ),
      );
    }
    return GestureDetector(
      onTap: onTapWithFeedback,
      child: GlassContainer(
        width: 48,
        height: 48,
        radius: 24,
        backgroundColor: isActive ? Colors.black.withValues(alpha: 0.8) : Colors.white.withValues(alpha: 0.1),
        borderColor: isActive ? RidenColors.primaryBlue : RidenColors.divider,
        child: Icon(
          icon,
          color: isActive ? Colors.white : RidenColors.primaryBlue,
          size: 28  .sp,
        ),
      ),
    );
  }
}
