import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// A short, dismissible notice about an expiring document.
class DocumentExpiryNotice {
  final String title;
  final String message;

  /// Runs when the driver taps "Open". Null means no Open action — it is not
  /// offered mid-ride, only after it (Menu › Documents).
  final VoidCallback? onOpen;

  /// This view is shared by document_expiring (DocumentExpiryPush) and the
  /// driver-activation decisions (DriverActivationPush), which need
  /// different sounds — callers pass the one that fits their push kind.
  /// Defaults to the generic ping for any caller that doesn't care.
  final Future<void> Function() sound;

  const DocumentExpiryNotice({
    required this.title,
    required this.message,
    this.onOpen,
    this.sound = RidenSnackbar.playSound,
  });

  bool get canOpen => onOpen != null;
}

/// Renders a [DocumentExpiryNotice] as a top snackbar: non-blocking, swipe to
/// dismiss, gone after a few seconds. It never navigates by itself.
class DocumentExpiryNoticeView {
  const DocumentExpiryNoticeView._();

  static void show(DocumentExpiryNotice notice) {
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
            color: const Color(0xFFC77D0A).withValues(alpha: 0.18),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.description_outlined,
            color: const Color(0xFFE0A030),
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
      debugLog('[doc-expiry] notice failed: $e');
    }
  }
}
