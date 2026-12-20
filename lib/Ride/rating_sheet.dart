import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/persistent_bottom_section.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/widgets/driver_avatar.dart';
import 'package:riden_driver_app/controllers/review_controller.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class RatingSheet extends StatefulWidget {
  final String passengerName;
  final String passengerImage;
  final int bookingId;
  final int passengerId;
  final String rideId;
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onComplete;

  const RatingSheet({
    super.key,
    required this.passengerName,
    required this.passengerImage,
    required this.bookingId,
    required this.passengerId,
    required this.rideId,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onComplete,
  });

  @override
  State<RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends State<RatingSheet> {
  int _rating = 0;
  final TextEditingController _feedbackController = TextEditingController();
  final ReviewController _reviewController = Get.put(ReviewController());

  void _handleRatingSelected(int rating) {
    setState(() => _rating = rating);
  }

  Future<void> _handleSubmit() async {
    final success = await _reviewController.submitReview(
      rideId: widget.rideId,
      rating: _rating.toDouble(),
      reviewText: _feedbackController.text,
    );

    if (success) {
      widget.onComplete();
    }
  }

  @override
  void dispose() {
    _feedbackController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 40,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: () => widget.onHomePressed(),
            ),
          ),
        ),

        // Standardized Responsive Sheet Overlay
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.9,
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Drag Handle
                  RidenDragHandle(onDismiss: widget.onHomePressed),

                  Flexible(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.symmetric(horizontal: 24.w),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(height: 20.h),
                          // Passenger Card
                          Center(
                            child: Container(
                              padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
                              decoration: BoxDecoration(
                                color: RidenColors.containerGray.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(20.r),
                                border: Border.all(color: RidenColors.divider),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  DriverAvatar(
                                    radius: 20,
                                    borderColor: RidenColors.accentCyan,
                                    borderWidth: 2,
                                    imageUrl: widget.passengerImage,
                                    name: widget.passengerName,
                                    isDriver: false,
                                  ),
                                  SizedBox(width: 12.w),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        widget.passengerName,
                                        style: AppTypography.bodyLarge(isDark ? Colors.white : Colors.black),
                                        overflow: TextOverflow.ellipsis,
                                        maxLines: 1,
                                      ),
                                      Text(
                                        "You reached the destination",
                                        style: AppTypography.bodySmall(isDark ? RidenColors.textSecondary : Colors.black54),
                                        overflow: TextOverflow.ellipsis,
                                        maxLines: 1,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          
                          SizedBox(height: 32.h),
                          
                          // Rating Header
                          Text(
                            "Please rate your Passenger",
                            style: AppTypography.h3(isDark ? Colors.white : Colors.black),
                          ),
                         
                          
                          SizedBox(height: 32.h),
                          
                          // Stars
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(5, (index) {
                              return GestureDetector(
                                onTap: () => _handleRatingSelected(index + 1),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 4.w),
                                  child: Icon(
                                    index < _rating ? Icons.star_rounded : Icons.star_outline_rounded,
                                    color: index < _rating
                                        ? RidenColors.primaryBlue
                                        : (isDark ? RidenColors.textSecondary.withValues(alpha: 0.4) : Colors.black26),
                                    size: 40.sp,
                                  ),
                                ),
                              );
                            }),
                          ),
                          
                          // Conditional Feedback Box
                          if (_rating > 0 && _rating < 5) ...[
                            SizedBox(height: 24.h),
                            Container(
                              padding: EdgeInsets.all(20.r),
                              decoration: BoxDecoration(
                                color: RidenColors.containerGray.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(20.r),
                                border: Border.all(color: RidenColors.divider),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    "Hey Driver!",
                                    style: AppTypography.bodyLarge(isDark ? Colors.white : Colors.black),
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                  ),
                                  SizedBox(height: 4.h),
                                  Text(
                                    "Tell us what can be improved?",
                                    style: AppTypography.bodyMedium(isDark ? RidenColors.textSecondary : Colors.black54),
                                  ),
                                  SizedBox(height: 16.h),
                                  TextField(
                                    controller: _feedbackController,
                                    maxLines: 3,
                                    style: GoogleFonts.poppins(color: isDark ? Colors.white : Colors.black),
                                    decoration: InputDecoration(
                                      hintText: "Type your feedback here...",
                                      hintStyle: GoogleFonts.poppins(
                                          color: isDark ? RidenColors.textSecondary.withValues(alpha: 0.5) : Colors.black38),
                                      border: InputBorder.none,
                                      filled: true,
                                      fillColor: isDark ? Colors.black26 : Colors.black.withValues(alpha: 0.05),
                                      contentPadding: EdgeInsets.all(12.r),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12.r),
                                        borderSide: BorderSide.none,
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12.r),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          
                          if (_rating > 0) ...[
                            SizedBox(height: 24.h),
                            Obx(() => GestureDetector(
                              onTap: _reviewController.isSubmitting.value
                                  ? null
                                  : _handleSubmit,
                              child: Container(
                                width: double.infinity,
                                height: 56,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: _reviewController.isSubmitting.value
                                        ? [Colors.grey, Colors.grey.shade700]
                                        : [Color(0xFF5B7CFA), Color(0xFF4A54E5)],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(16.r),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF4A54E5).withValues(alpha: 0.4),
                                      blurRadius: 15.r,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                alignment: Alignment.center,
                                child: _reviewController.isSubmitting.value
                                    ? SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          color: Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                                          strokeWidth: 2.5,
                                        ),
                                      )
                                    : Text(
                                        'Submit',
                                        style: AppTypography.button(
                                          Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                                        ),
                                      ),
                              ),
                            )),
                          ],
                          
                          SizedBox(height: 20.h),
                        ],
                      ),
                    ),
                  ),
                  
                  // Fixed Bottom Section
                  PersistentBottomSection(
                    onHomePressed: widget.onHomePressed,
                    onMenuPressed: widget.onMenuPressed,
                    onActionPressed: widget.onComplete,
                    actionText: "You are online now",
                    isHomeActive: true,
                  ),
                ],
              ),
            )),
          ),
        ),
      ],
    );
  }
}

