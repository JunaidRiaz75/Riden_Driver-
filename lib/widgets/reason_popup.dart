import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

class ReasonPopup extends StatefulWidget {
  final String title;
  final List<String> reasons;
  final Function(String) onSubmit;
  final VoidCallback? onBack;
  final bool showSuccessNotification;

  const ReasonPopup({
    super.key,
    required this.title,
    required this.reasons,
    required this.onSubmit,
    this.onBack,
    this.showSuccessNotification = true,
  });

  @override
  State<ReasonPopup> createState() => _ReasonPopupState();
}

class _ReasonPopupState extends State<ReasonPopup> {
  // No default selection — the driver must actively tap a reason before
  // Submit enables (it stays disabled while this is null, see the button
  // below). Previously pre-selected reasons[0], so a cancellation/early-drop
  // could be submitted without the driver ever choosing a reason.
  String? _selectedReason;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(24.r),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1642),
          borderRadius: BorderRadius.circular(32.r),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 30.r,
              spreadRadius: 10.r,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                if (widget.onBack != null)
                  GestureDetector(
                    onTap: widget.onBack,
                    child: Container(
                      padding: EdgeInsets.all(1.r),
                      margin: EdgeInsets.only(right: 4.w),
                      child: Icon(
                        Icons.arrow_back_ios_new,
                        color: Colors.white,
                        size: 16.sp,
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    widget.title,
                    style: AppTypography.h3(Colors.white),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    padding: EdgeInsets.all(4.r),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Icon(Icons.close, color: Colors.white, size: 16.sp),
                  ),
                ),
              ],
            ),
            SizedBox(height: 32.h),

            // Reasons List
            Column(
              children: widget.reasons.map((reason) {
                final isSelected = _selectedReason == reason;
                return GestureDetector(
                  onTap: () => setState(() => _selectedReason = reason),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(vertical: 12.h),
                    child: Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF4A54E5)
                                  : Colors.white24,
                              width: 2,
                            ),
                          ),
                          child: isSelected
                              ? Center(
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: Color(0xFF4A54E5),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                        SizedBox(width: 16.w),
                        Expanded(
                          child: Text(
                            reason,
                            style: AppTypography.bodyLarge(
                              isSelected ? Colors.white : Colors.white70,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),

            SizedBox(height: 32.h),

            // Submit Button
            GestureDetector(
              onTap: _selectedReason != null
                  ? () {
                      widget.onSubmit(_selectedReason!);
                      if (widget.showSuccessNotification) {
                        RidenSnackbar.success(
                          title: 'Success',
                          message: '${widget.title} recorded successfully.',
                        );
                      }
                      Navigator.pop(context);
                    }
                  : null,
              child: Container(
                width: double.infinity,
                height: 56,
                decoration: BoxDecoration(
                  gradient: _selectedReason != null
                      ? LinearGradient(
                          colors: [Color(0xFF5B7CFA), Color(0xFF4A54E5)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        )
                      : null,
                  color: _selectedReason != null ? null : Colors.white10,
                  borderRadius: BorderRadius.circular(16.r),
                  boxShadow: _selectedReason != null
                      ? [
                          BoxShadow(
                            color: const Color(
                              0xFF4A54E5,
                            ).withValues(alpha: 0.4),
                            blurRadius: 15.r,
                            offset: const Offset(0, 6),
                          ),
                        ]
                      : [],
                ),
                alignment: Alignment.center,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16.w),
                  child: Text(
                    'Submit',
                    style: AppTypography.button(Colors.white),
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
