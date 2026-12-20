import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/services/notification_router.dart';

class NotificationSheet extends StatelessWidget {
  final VoidCallback onBackPressed;
  final VoidCallback onDismiss;
  final VoidCallback onMenuPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;

  const NotificationSheet({
    super.key,
    required VoidCallback onHomePressed,
    VoidCallback? onBackPressed,
    VoidCallback? onDismiss,
    required this.onMenuPressed,
    required this.onActionPressed,
    required this.currentActionText,
  }) : onBackPressed = onBackPressed ?? onHomePressed,
       onDismiss = onDismiss ?? onHomePressed;

  @override
  Widget build(BuildContext context) {
    // Standardized Responsive Sheet Overlay
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
          // Tablets: the same phone-width column as the rest of the app.
          maxWidth: TabletLayout.sheetMaxWidth(context),
        ),
        child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: CustomPaint(
          painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
          child: Container(
            decoration: BoxDecoration(
              color: context.sheetBackground,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(30.r),
                topRight: Radius.circular(30.r),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.5),
                  blurRadius: 20.r,
                  offset: const Offset(0, -5),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Handle bar (also swipe-down-to-dismiss)
                RidenDragHandle(onDismiss: onDismiss),
                SizedBox(height: 20.h),

                // Header
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24.w),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: onBackPressed,
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.05),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.arrow_back, color: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black, size: 20.sp),
                        ),
                      ),
                      SizedBox(width: 16.w),
                      Expanded(
                        child: Text(
                          'Notifications',
                          style: AppTypography.h2(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
                        ),
                      ),
                      GestureDetector(
                        onTap: () {
                          if (Get.isRegistered<NotificationController>()) {
                            Get.find<NotificationController>().markAllAsRead();
                          }
                        },
                        child: Text(
                          'Mark all as read',
                          style: AppTypography.label(RidenColors.primaryBlue),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 24.h),

                // Notification List
                Flexible(
                  child: GetX<NotificationController>(
                    init: Get.find<NotificationController>(),
                    builder: (controller) {
                      if (controller.notifications.isEmpty) {
                        if (controller.isSyncing.value) {
                          return const Center(child: CircularProgressIndicator());
                        }
                        return Center(
                          child: Text(
                            'No activity yet.',
                            style: AppTypography.bodyMedium(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white70 : Colors.black87),
                          ),
                        );
                      }

                      return RefreshIndicator(
                        onRefresh: controller.syncFromServer,
                        child: ListView.builder(
                          shrinkWrap: true,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.symmetric(horizontal: 24.w),
                          itemCount: controller.notifications.length,
                          itemBuilder: (context, index) {
                            final n = controller.notifications[index];
                            return _buildNotificationTile(context, n);
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        )),
      ),
    );
  }

  /// Closes the sheet after a row routed somewhere, without touching any
  /// screen the router just pushed. Home embeds this sheet in its own Stack
  /// (not a route), so it closes through Home's callback; a plain
  /// `Get.back()` there would pop the screen the row just opened. Shown via
  /// `Get.bottomSheet` (riden_top_bar.dart), the sheet is its own popup
  /// route: pop it if it is still on top, otherwise remove it from under
  /// the new screen.
  void _closeAfterRouting(ModalRoute<dynamic>? route) {
    if (route is! PopupRoute) {
      onBackPressed();
      return;
    }
    if (!route.isActive) return;
    if (route.isCurrent) {
      route.navigator?.pop();
    } else {
      route.navigator?.removeRoute(route);
    }
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: AppTypography.label(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
    );
  }

  Widget _buildNotificationTile(
    BuildContext context,
    AppNotificationModel notification,
  ) {
    final isDark = Theme.of(Get.context!).brightness == Brightness.dark;
    return GestureDetector(
      onTap: () {
        if (Get.isRegistered<NotificationController>()) {
          Get.find<NotificationController>().markAsRead(notification.id);
        }
        // Route on the backend's payload, same as tapping the system push.
        // Only close the sheet when it actually went somewhere — otherwise the
        // driver loses their place for nothing. Captured before routing: the
        // router may push a screen on top of this sheet.
        final route = ModalRoute.of(context);
        if (NotificationRouter.openFromData(notification.data)) {
          _closeAfterRouting(route);
        }
      },
      behavior: HitTestBehavior.opaque,
      child: Padding(
      padding: EdgeInsets.only(bottom: 24.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Icon
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: RidenColors.primaryBlue.withValues(alpha: 0.4),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _getIconData(notification.icon),
              color: Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black,
              size: 24.sp,
            ),
          ),
          SizedBox(width: 16.w),
          
          // Content
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  notification.title,
                  style: AppTypography.bodyLarge(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
                ),
                SizedBox(height: 4.h),
                Text(
                  notification.message,
                  style: AppTypography.bodySmall(Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white70 : Colors.black87).copyWith(height: 1.4),
                ),
              ],
            ),
          ),
          
          // Time
          SizedBox(width: 8.w),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                notification.time,
                style: AppTypography.caption(isDark ? Colors.white38 : Colors.black54),
              ),
              if (!notification.isRead) ...[
                SizedBox(height: 6.h),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: RidenColors.primaryBlue,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
      ),
    );
  }

  IconData _getIconData(String iconType) {
    switch (iconType) {
      case 'ride_request':
      case 'new_booking':
        return Icons.local_taxi_outlined;
      case 'ride_accepted':
        return Icons.check_circle_outline;
      case 'ride_cancelled':
        return Icons.cancel_outlined;
      case 'ride_completed':
        return Icons.flag_outlined;
      case 'ride_status':
        return Icons.directions_car_outlined;
      case 'message':
      case 'chat':
        return Icons.chat_bubble_outline;
      case 'call':
        return Icons.call_outlined;
      case 'complaint':
        return Icons.report_problem_outlined;
      case 'online':
        return Icons.wifi_tethering;
      case 'offline':
        return Icons.wifi_tethering_off;
      case 'payment':
        return Icons.credit_card;
      case 'discount':
        return Icons.percent;
      case 'card':
        return Icons.credit_card;
      case 'wallet':
        return Icons.account_balance_wallet_outlined;
      case 'document_request':
        return Icons.upload_file_outlined;
      default:
        return Icons.notifications_none;
    }
  }

}



