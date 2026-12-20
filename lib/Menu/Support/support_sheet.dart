import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/screens/trip_issues/trip_issue_entry.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/emergency_number_builder.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class SupportSheet extends StatelessWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final VoidCallback onCallPressed;
  final VoidCallback onChatPressed;
  final VoidCallback onComplaintPressed;
  /// "My trip reports" (trip-issue reports); shown only when set and the
  /// server has reports.
  final VoidCallback? onMyReportsPressed;
  final String currentActionText;

  const SupportSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.onCallPressed,
    required this.onChatPressed,
    required this.onComplaintPressed,
    this.onMyReportsPressed,
    required this.currentActionText,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30.h,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: onBackPressed,
            ),
          ),
        ),

        // Bottom Sheet
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(onDismiss: onHomePressed),
                    SizedBox(height: 24.h),

                    // Header with Underline
                    Column(
                      children: [
                        Text(
                          "Support",
                          style: AppTypography.h1(
                            Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black,
                          ),
                        ),
                        SizedBox(height: 4.h),
                        Container(
                          width: 100,
                          height: 2,
                          decoration: BoxDecoration(
                            color: RidenColors.primaryBlue,
                            borderRadius: BorderRadius.circular(1.r),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 32.h),

                    // Scrollable Content
                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.symmetric(horizontal: 30.w),
                        child: Column(
                          children: [
                             // Row 1: Two buttons
                             Row(
                               children: [
                                 Expanded(
                                   child: EmergencyNumberBuilder(
                                     builder: (context, callLabel) =>
                                         _buildSupportButton(
                                       icon: Icons.phone_in_talk_outlined,
                                       label: callLabel,
                                       width: double.infinity,
                                       iconColor: const Color(0xFFFF161F),
                                       onTap: onCallPressed,
                                     ),
                                   ),
                                 ),
                                 SizedBox(width: 12.w),
                                 Expanded(
                                   child: Obx(() => _buildSupportButton(
                                         icon: Icons.chat_bubble_outline,
                                         label: "Instant Support",
                                         width: double.infinity,
                                         iconColor: const Color(0xFF4A54E5),
                                         badgeCount: Get.find<BookingController>()
                                             .unreadSupportCount
                                             .value,
                                         onTap: onChatPressed,
                                       )),
                                 ),
                               ],
                             ),
                            SizedBox(height: 16.h),
                            // Row 2: One wide button
                            _buildSupportButton(
                              icon: Icons.confirmation_number_outlined,
                              label: "Submit Complaint Ticket",
                              width: double.infinity,
                              iconColor: Colors.blue,
                              onTap: onComplaintPressed,
                            ),
                            if (onMyReportsPressed != null)
                              TripIssueFlagGate(
                                child: Padding(
                                  padding: EdgeInsets.only(top: 16.h),
                                  child: _buildSupportButton(
                                    icon: Icons.outlined_flag_rounded,
                                    label: "My trip reports",
                                    width: double.infinity,
                                    iconColor: const Color(0xFF12C5ED),
                                    onTap: onMyReportsPressed!,
                                  ),
                                ),
                              ),
                            SizedBox(height: 30.h),
                          ],
                        ),
                      ),
                    ),

                    // Fixed Bottom Section
                    /* PersistentBottomSection(
                      onHomePressed: onHomePressed,
                      onMenuPressed: onMenuPressed,
                      onActionPressed: onActionPressed,
                      actionText: 'You are online now',
                      isMenuActive: true,
                    ), */
                  ],
                ),
              ),
            )),
          ),
        ),
      ],
    );
  }

  Widget _buildSupportButton({
    required IconData icon,
    required String label,
    required double width,
    required Color iconColor,
    VoidCallback? onTap,
    int badgeCount = 0,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GlassContainer(
            width: width,
            height: 48,
            radius: 16.r,
            backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap ?? () {},
              borderRadius: BorderRadius.circular(16.r),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.w),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: EdgeInsets.all(4.r),
                      decoration: BoxDecoration(
                        color: iconColor.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, color: iconColor, size: 20.sp),
                    ),
                    SizedBox(width: 10.w),
                    Flexible(
                      child: Text(
                        label,
                        style: AppTypography.button(
                          Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (badgeCount > 0)
          Positioned(
            top: -6,
            right: -6,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
              constraints: BoxConstraints(minWidth: 20.w),
              decoration: const BoxDecoration(
                color: Color(0xFFE0433B),
                shape: BoxShape.circle,
              ),
              child: Text(
                badgeCount > 9 ? '9+' : '$badgeCount',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }
}




