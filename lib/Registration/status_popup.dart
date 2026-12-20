import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/custom_button.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

enum ApprovalStatus { waiting, blocked, approved }

class StatusPopup extends StatelessWidget {
  final ApprovalStatus status;
  final VoidCallback? onAction;

  const StatusPopup({
    super.key,
    required this.status,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: 24.w),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF100D30)
              : Colors.white,
          borderRadius: BorderRadius.circular(24.r),
          border: Border.all(
            color: Theme.of(context).brightness == Brightness.dark
                ? Colors.white.withValues(alpha: 0.1)
                : Colors.black.withValues(alpha: 0.08),
          ),
        ),
        child: CustomPaint(
          painter: ConicBorderPainter(radius: 24, onlyTop: false, lightMode: Theme.of(context).brightness != Brightness.dark),
          child: Padding(
            padding: EdgeInsets.all(24.r),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildIcon(),
                SizedBox(height: 24.h),
                Text(
                  _getTitle(),
                  style: AppTypography.h2(Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
                ),
                SizedBox(height: 16.h),
                Text(
                  _getMessage(),
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyMedium(Theme.of(context).brightness == Brightness.dark
                          ? Colors.white.withValues(alpha: 0.6)
                          : Colors.black54)
                      .copyWith(height: 1.5),
                ),
                if (status != ApprovalStatus.waiting) ...[
                  SizedBox(height: 30.h),
                  CustomButton(
                    text: _getButtonText(),
                    isBlue: status == ApprovalStatus.approved,
                    isRed: status == ApprovalStatus.blocked,
                    onPressed: onAction ?? () {},
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
  );
}

  Widget _buildIcon() {
    IconData icon;
    Color bgColor;
    
    switch (status) {
      case ApprovalStatus.waiting:
        icon = Icons.access_time;
        bgColor = const Color(0xFF4A54E5);
        break;
      case ApprovalStatus.blocked:
        icon = Icons.warning_amber_rounded;
        bgColor = const Color(0xFFF43636);
        break;
      case ApprovalStatus.approved:
        icon = Icons.check;
        bgColor = const Color(0xFF268D60);
        break;
    }

    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: bgColor.withValues(alpha: 0.2),
        shape: BoxShape.circle,
        border: Border.all(color: bgColor.withValues(alpha: 0.5), width: 2),
      ),
      child: Icon(icon, color: bgColor, size: 32.sp),
    );
  }

  String _getTitle() {
    switch (status) {
      case ApprovalStatus.waiting: return 'Wait For Approval';
      case ApprovalStatus.blocked: return 'You Are Blocked';
      case ApprovalStatus.approved: return 'You Are Approved';
    }
  }

  String _getMessage() {
    switch (status) {
      case ApprovalStatus.waiting:
        return 'Your account has not been approved yet.\nPlease be patient and wait for the approval of your Documents.';
      case ApprovalStatus.blocked:
        return 'Your account has been blocked due to policy violation. Please contact support to activate your account.';
      case ApprovalStatus.approved:
        return 'Your account has been approved by us. Thanks for choosing us. Please click Go Online to start your first trip.';
    }
  }

  String _getButtonText() {
    switch (status) {
      case ApprovalStatus.waiting: return '';
      case ApprovalStatus.blocked: return 'Contact Support';
      case ApprovalStatus.approved: return 'Go Online';
    }
  }
}

