import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/home/notification.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

class RidenBranding extends StatelessWidget {
  const RidenBranding({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        'RIDEN',
        style: GoogleFonts.audiowide(
          fontSize: 28.sp,
          fontWeight: FontWeight.w500,
          letterSpacing: 2,
          color: Theme.of(context).brightness == Brightness.dark
              ? Colors.white.withValues(alpha: 0.2)
              : AppColors.primaryBlue.withValues(alpha: 0.3),
        ),
      ),
    );
  }
}

class RidenTopBar extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback? onNotificationTap;
  // False only for screens that already have another, non-redundant way to
  // go back (e.g. Home Options, dismissed by swiping its sheet down) — the
  // bell stays either way. Every existing caller keeps the back arrow.
  final bool showBack;
  const RidenTopBar({
    super.key,
    required this.onBack,
    this.onNotificationTap,
    this.showBack = true,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 10.h),
      child: Row(
        mainAxisAlignment: showBack
            ? MainAxisAlignment.spaceBetween
            : MainAxisAlignment.end,
        children: [
          if (showBack)
            _buildCircularButton(
              icon: Icons.arrow_back,
              onTap: onBack,
            ),
          _buildCircularButton(
            icon: Icons.notifications_none_outlined,
            onTap: onNotificationTap ?? () => _openNotificationScreen(context),
            showBadge: true,
          ),
        ],
      ),
    );
  }

  void _openNotificationScreen(BuildContext context) {
    // Opening the bell is the moment the feed matters — pull the server side
    // before showing it rather than relying on the fetch done at startup.
    if (Get.isRegistered<NotificationController>()) {
      Get.find<NotificationController>().syncFromServer();
    }
    Get.bottomSheet(
      NotificationSheet(
        onHomePressed: () => Get.back(),
        onBackPressed: () => Get.back(),
        onDismiss: () => Get.back(),
        onMenuPressed: () => Get.back(),
        onActionPressed: () => Get.back(),
        currentActionText: 'Close',
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  Widget _buildCircularButton({
    required IconData icon,
    VoidCallback? onTap,
    bool showBadge = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        children: [
          Container(
            width: 35,
            height: 35,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 10.r,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.black, size: 24.sp),
          ),
          // Badge tracks the real unread count rather than being always-on.
          if (showBadge && Get.isRegistered<NotificationController>())
            Positioned(
              right: 2,
              top: 2,
              child: Obx(() {
                final unread =
                    Get.find<NotificationController>().unreadCount.value;
                if (unread == 0) return const SizedBox.shrink();
                return Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: Colors.red,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                );
              }),
            ),
        ],
      ),
    );
  }
}
