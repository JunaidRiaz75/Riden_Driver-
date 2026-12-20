import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/lost_item_inbox.dart';
import 'package:riden_driver_app/services/lost_item_push.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// "A passenger asked about a lost item" — the way back to a chat whose push
/// arrived mid-ride (or that the driver hasn't opened yet). Sits at the top of
/// HomeScreen (wrap it in a top-anchored Positioned). Dismissible, never shown while a ride is in progress ([suppress]
/// is HomeScreen's own state; a live booking also hides it), and the chat is
/// always still reachable from the trip in Menu › Activities.
class LostItemBanner extends StatelessWidget {
  const LostItemBanner({super.key, this.suppress = false});

  /// HomeScreen is on a ride screen (offer, pickup, drive, rating).
  final bool suppress;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final alerts = LostItemInbox.I.alerts;
      // Read the live booking inside Obx so the banner appears the moment the
      // ride ends.
      final booking = Get.isRegistered<BookingController>()
          ? Get.find<BookingController>().rxCurrentBooking.value
          : null;
      final rideBusy = booking != null && !booking.isFinished;
      if (alerts.isEmpty || suppress || rideBusy) {
        return const SizedBox.shrink();
      }
      final latest = alerts.first;
      final more = alerts.length - 1;
      final headline = latest.hasNewMessage
          ? 'New message about a lost item'
          : 'Lost item reported';
      return SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(14.w, 8.h, 14.w, 0),
          child: Dismissible(
            key: ValueKey('lost-item-banner-${latest.rideId}'),
            direction: DismissDirection.up,
            onDismissed: (_) => LostItemInbox.I.remove(latest.rideId),
            child: Material(
              color: const Color(0xFF16213A).withValues(alpha: 0.97),
              borderRadius: BorderRadius.circular(16.r),
              elevation: 6,
              child: InkWell(
                borderRadius: BorderRadius.circular(16.r),
                onTap: () => LostItemPush.requestOpen(latest.rideId),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12.w, 10.h, 4.w, 10.h),
                  child: Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(8.r),
                        decoration: BoxDecoration(
                          color: RidenColors.accentCyan.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.backpack_outlined,
                          color: RidenColors.accentCyan,
                          size: 20.sp,
                        ),
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              headline,
                              style: AppTypography.label(
                                Colors.white,
                              ).copyWith(fontWeight: FontWeight.w600),
                            ),
                            Text(
                              more > 0
                                  ? 'Tap to chat · $more more waiting'
                                  : 'Tap to chat with the passenger',
                              style: AppTypography.caption(
                                RidenColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            LostItemPush.requestOpen(latest.rideId),
                        child: Text(
                          'Open',
                          style: AppTypography.label(
                            RidenColors.accentCyan,
                          ).copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Dismiss',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => LostItemInbox.I.remove(latest.rideId),
                        icon: Icon(
                          Icons.close,
                          color: RidenColors.textSecondary,
                          size: 18.sp,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}
