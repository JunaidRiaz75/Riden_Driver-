import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// A short, dismissible notice about a lost-item chat.
class LostItemNotice {
  final String title;
  final String message;
  final String rideId;

  /// Runs when the driver taps "Open". Null means no Open action — the chat
  /// is not offered mid-ride, only after it (home banner, Menu › Activities).
  final VoidCallback? onOpen;

  /// A report/message notice needs the driver's action (check the vehicle,
  /// reply); a "case closed" notice doesn't, so callers pass the sound that
  /// fits. Defaults to the generic ping for any caller that doesn't care.
  final Future<void> Function() sound;

  const LostItemNotice({
    required this.title,
    required this.message,
    required this.rideId,
    this.onOpen,
    this.sound = RidenSnackbar.playSound,
  });

  bool get canOpen => onOpen != null;
}

/// Renders a [LostItemNotice] as a top snackbar: non-blocking, swipe to
/// dismiss, gone after a few seconds. It never navigates by itself.
class LostItemNoticeView {
  const LostItemNoticeView._();

  static void show(LostItemNotice notice) {
    try {
      notice.sound();
      Get.snackbar(
        '',
        '',
        titleText: Text(
          notice.title,
          style: AppTypography.h3(Colors.white).copyWith(fontSize: 15.sp),
        ),
        messageText: Text(
          notice.message,
          style: AppTypography.bodySmall(RidenColors.textSecondary),
        ),
        icon: Container(
          margin: EdgeInsets.only(left: 10.w),
          padding: EdgeInsets.all(8.r),
          decoration: BoxDecoration(
            color: RidenColors.accentCyan.withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.backpack_outlined,
            color: RidenColors.accentCyan,
            size: 22.sp,
          ),
        ),
        mainButton: notice.canOpen
            ? TextButton(
                onPressed: () {
                  Get.closeCurrentSnackbar();
                  notice.onOpen!();
                },
                child: Text(
                  'Open',
                  style: AppTypography.label(
                    RidenColors.accentCyan,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              )
            : null,
        backgroundColor: const Color(0xFF16213A).withValues(alpha: 0.97),
        snackPosition: SnackPosition.TOP,
        margin: EdgeInsets.symmetric(horizontal: 16.w, vertical: 16.h),
        borderRadius: 16.r,
        duration: const Duration(seconds: 7),
        isDismissible: true,
        dismissDirection: DismissDirection.up,
        forwardAnimationCurve: Curves.easeOutCubic,
        boxShadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      );
    } catch (e) {
      // ignore: avoid_print
      debugLog('[lost-item] notice failed: $e');
    }
  }
}
