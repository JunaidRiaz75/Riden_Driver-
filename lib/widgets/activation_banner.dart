import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// "Account not activated yet" on Home (K0-1). A driver who relaunches while
/// waiting for approval lands on Home; this is the way back to the Approval
/// status screen. Shown only once the server has answered and said
/// `can_go_online: false` (never on a guess, so an activated driver never
/// sees it flash), hidden as soon as the driver is activated.
class ActivationBanner extends StatelessWidget {
  const ActivationBanner({super.key, required this.onOpen});

  final VoidCallback onOpen;

  static String headline(DriverActivationStatus s) => s.isRejected
      ? 'Application not approved'
      // An activated driver held by the photo check (Item 3) isn't
      // "not activated".
      : s.photoCheck != null
          ? s.onboardingHeadline
          : 'Account not activated yet';

  static String subline(DriverActivationStatus s) {
    if (s.isRejected) return 'Tap for details';
    final next = s.nextStepRow;
    if (next != null && next.needsDriver) return 'Action needed: ${next.label}';
    // Phase K Item 4: everything left is on Riden.
    if (s.effectiveOnboardingStatus ==
        DriverActivationStatus.onboardingUnderReview) {
      return "Everything's in — we're reviewing it";
    }
    return "Tap to see what's left";
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final s = DriverActivationService.I.status.value;
      if (s == null || s.canGoOnline) return const SizedBox.shrink();
      // A missing/rejected document already gets its own red banner
      // (ActivationBlockingPrompt) naming the document; showing this one too
      // would just repeat "action needed: documents" in duller words. It
      // comes back by itself once the upload clears that step (into review,
      // or fully approved).
      final docStep = s.documentsStep;
      if (docStep != null && docStep.needsDriver && docStep.blocking) {
        return const SizedBox.shrink();
      }
      final color = s.isRejected ? RidenColors.brandRed : RidenColors.warningYellow;
      return SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(14.w, 8.h, 14.w, 0),
          child: Material(
            key: const Key('activation-banner'),
            color: const Color(0xFF16213A).withValues(alpha: 0.97),
            borderRadius: BorderRadius.circular(16.r),
            elevation: 6,
            child: InkWell(
              borderRadius: BorderRadius.circular(16.r),
              onTap: onOpen,
              child: Padding(
                padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 10.h),
                child: Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(8.r),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        s.isRejected ? Icons.info_outline : Icons.hourglass_top_rounded,
                        color: color,
                        size: 20.sp,
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            headline(s),
                            style: AppTypography.label(Colors.white)
                                .copyWith(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            subline(s),
                            style: AppTypography.caption(RidenColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      'View status',
                      style: AppTypography.label(RidenColors.accentCyan)
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}
