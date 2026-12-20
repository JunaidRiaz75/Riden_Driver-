import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/staff_message.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';

/// What the driver tapped on a staff message pop-up.
enum StaffMessageChoice { action, reply, later }

/// "Message from the Riden team" (owner-approved design C, 2026-12-10): the
/// app's dialog look (StatusPopup) with the message, the action button when
/// the message has one, then Reply and Later.
class StaffMessagePopup extends StatelessWidget {
  const StaffMessagePopup({
    super.key,
    required this.message,
    required this.onChoice,
  });

  final StaffMessage message;
  final void Function(StaffMessageChoice choice) onChoice;

  static const fromLabel = 'MESSAGE FROM THE RIDEN TEAM';
  static const _accent = Color(0xFF4A54E5);

  /// Shows [message] over the current screen. Back counts as Later; the
  /// barrier doesn't close it. Closed by popping its own route (not
  /// Get.back(), which closes an open snackbar instead — close_sheet.dart).
  static Future<StaffMessageChoice?> show(StaffMessage message) {
    return Get.dialog<StaffMessageChoice>(
      Builder(
        builder: (ctx) {
          void close(StaffMessageChoice c) {
            final route = ModalRoute.of(ctx);
            if (route == null || !route.isActive) return;
            if (route.isCurrent) {
              Navigator.of(ctx).pop(c);
            } else {
              Navigator.of(ctx).removeRoute(route, c);
            }
          }

          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) close(StaffMessageChoice.later);
            },
            child: StaffMessagePopup(message: message, onChoice: close),
          );
        },
      ),
      barrierDismissible: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : Colors.black;
    final action = message.action;
    return Dialog(
      key: const Key('staff-message-popup'),
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: 24.w),
      child: Container(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF100D30) : Colors.white,
          borderRadius: BorderRadius.circular(24.r),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.1)
                : Colors.black.withValues(alpha: 0.08),
          ),
        ),
        child: CustomPaint(
          painter: ConicBorderPainter(
            radius: 24,
            onlyTop: false,
            lightMode: !dark,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.8,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.all(24.r),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _icon(),
                  SizedBox(height: 16.h),
                  Text(
                    fromLabel,
                    textAlign: TextAlign.center,
                    style: AppTypography.caption(const Color(0xFF8D8BFF))
                        .copyWith(letterSpacing: 0.4),
                  ),
                  SizedBox(height: 6.h),
                  Text(
                    message.title,
                    key: const Key('staff-message-title'),
                    textAlign: TextAlign.center,
                    style: AppTypography.h2(fg),
                  ),
                  SizedBox(height: 14.h),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      message.body,
                      key: const Key('staff-message-body'),
                      style: AppTypography.bodyMedium(
                        dark
                            ? Colors.white.withValues(alpha: 0.75)
                            : Colors.black87,
                      ).copyWith(height: 1.5),
                    ),
                  ),
                  SizedBox(height: 24.h),
                  if (action != null) ...[
                    CustomButton(
                      key: const Key('staff-message-action'),
                      text: action.label,
                      isBlue: true,
                      onPressed: () => onChoice(StaffMessageChoice.action),
                    ),
                    SizedBox(height: 12.h),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: _secondary(
                          context,
                          'Reply',
                          const Key('staff-message-reply'),
                          StaffMessageChoice.reply,
                        ),
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: _secondary(
                          context,
                          'Later',
                          const Key('staff-message-later'),
                          StaffMessageChoice.later,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _icon() => Container(
    width: 64,
    height: 64,
    decoration: BoxDecoration(
      color: _accent.withValues(alpha: 0.2),
      shape: BoxShape.circle,
      border: Border.all(color: _accent.withValues(alpha: 0.5), width: 2),
    ),
    child: Icon(Icons.chat_bubble_outline_rounded, color: _accent, size: 30.sp),
  );

  Widget _secondary(
    BuildContext context,
    String text,
    Key key,
    StaffMessageChoice choice,
  ) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: dark ? const Color(0xFF221F4A) : const Color(0xFFE7EFFC),
      borderRadius: BorderRadius.circular(12.r),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(12.r),
        onTap: () => onChoice(choice),
        child: SizedBox(
          height: 44,
          child: Center(
            child: Text(
              text,
              style: AppTypography.label(
                dark ? const Color(0xFFD0CFF5) : const Color(0xFF3A2DB5),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
