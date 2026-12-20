import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class PasswordChangedSheet extends StatelessWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onGoBackToHome;
  final VoidCallback onActionPressed;
  final String currentActionText;

  const PasswordChangedSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onGoBackToHome,
    required this.onActionPressed,
    required this.currentActionText,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30,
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
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: CustomPaint(
              painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
              child: Container(
                decoration: BoxDecoration(
                  color: context.sheetBackground,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(30.r),
                    topRight: Radius.circular(30.r),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(onDismiss: onHomePressed),

                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 24.h, 20.w, 0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: EdgeInsets.only(top: 20.h, right: 35.w),
                              child: Image.asset(
                                'assets/images/ok.png',
                                width: 180,
                                height: 180,
                                fit: BoxFit.contain,
                              ),
                            ),
                            
                            // Success Message
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: 40.w),
                              child: Text(
                                "Your Password Has Been Changed",
                                textAlign: TextAlign.center,
                                style: AppTypography.bodyLarge(Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
                              ),
                            ),
                            SizedBox(height: 30.h),
                            // Go Back To Home Button
                            RidenPrimaryButton(
                              text: "Go Back To Home",
                              onTap: onGoBackToHome,
                            ),
                            SizedBox(height: 30.h),
                          ],
                        ),
                      ),
                    ),

                    // Constant Fixed Bottom Section
                   /*  PersistentBottomSection(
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
}


