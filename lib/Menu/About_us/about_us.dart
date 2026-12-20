import 'package:get/get.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class AboutUsSheet extends StatelessWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onBackPressed;
  final String currentActionText;
  final VoidCallback onActionPressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onFaqPressed;
  final VoidCallback onLegalPressed;
  final VoidCallback onTermsPressed;
  final VoidCallback onSupportPressed;

  const AboutUsSheet({
    super.key,
    required this.onHomePressed,
    required this.onBackPressed,
    required this.currentActionText,
    required this.onActionPressed,
    required this.onMenuPressed,
    required this.onFaqPressed,
    required this.onLegalPressed,
    required this.onTermsPressed,
    required this.onSupportPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 40,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: onBackPressed,
            ),
          ),
        ),

        // Standardized Responsive Sheet Overlay
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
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

                    // Header
                    Text(
                      "About Us",
                      style: AppTypography.h2(
                          Theme.of(Get.context!).brightness == Brightness.dark ? Colors.white : Colors.black),
                    ),
                    SizedBox(height: 12.h),

                    // Content
                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 0, 20.w, 20.h),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Grid of 4 Buttons
                            GridView.count(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              crossAxisCount: 2,
                              mainAxisSpacing: 16,
                              crossAxisSpacing: 16,
                              childAspectRatio: 178 / 48,
                              children: [
                                _buildInfoButton(Icons.question_answer, "FAQ'S", onTap: onFaqPressed),
                                _buildInfoButton(Icons.help_outline, "Help", onTap: onSupportPressed),
                                _buildInfoButton(Icons.gavel_outlined, "Legal", onTap: onLegalPressed),
                                _buildInfoButton(Icons.description_outlined, "Terms & Condition", onTap: onTermsPressed),
                              ],
                            ),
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

  Widget _buildInfoButton(IconData icon, String label, {VoidCallback? onTap}) {
    return GlassContainer(
      radius: 16.r,
      backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap ?? () {},
          borderRadius: BorderRadius.circular(16.r),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12.w),
            child: Row(
              children: [
                // Icon in a blue container
                Container(
                  padding: EdgeInsets.all(6.r),
                  decoration: BoxDecoration(
                    color: RidenColors.primaryBlue,
                    borderRadius: BorderRadius.circular(8.r),
                  ),
                  child: Icon(icon, color: Colors.white, size: 16.sp),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    label,
                    style: AppTypography.label(Get.context!.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}




