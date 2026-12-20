import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/services/nav_guidance.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

/// The turn-by-turn banner: the next manoeuvre, how far away, and the road it
/// turns onto, with a button to switch the spoken prompts on or off.
class NavBanner extends StatelessWidget {
  const NavBanner({super.key});

  static IconData iconFor(NavIcon i) => switch (i) {
        NavIcon.left => Icons.turn_left_rounded,
        NavIcon.right => Icons.turn_right_rounded,
        NavIcon.slightLeft => Icons.turn_slight_left_rounded,
        NavIcon.slightRight => Icons.turn_slight_right_rounded,
        NavIcon.sharpLeft => Icons.turn_sharp_left_rounded,
        NavIcon.sharpRight => Icons.turn_sharp_right_rounded,
        NavIcon.straight => Icons.straight_rounded,
        NavIcon.uTurn => Icons.u_turn_left_rounded,
        NavIcon.roundabout => Icons.roundabout_right_rounded,
        NavIcon.merge => Icons.merge_rounded,
        NavIcon.forkLeft => Icons.fork_left_rounded,
        NavIcon.forkRight => Icons.fork_right_rounded,
        NavIcon.rampLeft => Icons.ramp_left_rounded,
        NavIcon.rampRight => Icons.ramp_right_rounded,
        NavIcon.arrive => Icons.flag_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final tracking = Get.find<TrackingService>();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Obx(() {
      final st = tracking.nav.value;
      if (st == null) return const SizedBox.shrink();
      final step = st.step;
      final bg = dark
          ? RidenColors.sheetBackground.withValues(alpha: 0.94)
          : Colors.white.withValues(alpha: 0.95);
      final fg = dark ? Colors.white : AppColors.textDark;
      final sub = dark ? RidenColors.textSecondary : AppColors.textLight;
      final voiceOn = tracking.navVoice.value;
      return Semantics(
        label: '${NavGuidance.shortDistance(st.distanceM)}, ${step.instruction}',
        child: Container(
          padding: EdgeInsets.fromLTRB(10.w, 8.h, 6.w, 8.h),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18.r),
            border: Border.all(
              color: RidenColors.primaryBlue.withValues(alpha: 0.45),
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4)),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 42.w,
                height: 42.w,
                decoration: BoxDecoration(
                  color: RidenColors.primaryBlue,
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Icon(iconFor(step.icon), color: Colors.white, size: 28.sp),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      NavGuidance.shortDistance(st.distanceM),
                      style: GoogleFonts.poppins(
                        color: fg,
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      step.instruction,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(color: sub, fontSize: 11.5.sp, height: 1.2),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: voiceOn ? 'Mute voice guidance' : 'Turn on voice guidance',
                visualDensity: VisualDensity.compact,
                onPressed: () => tracking.setNavVoice(!voiceOn),
                icon: Icon(
                  voiceOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                  color: voiceOn ? RidenColors.primaryBlue : sub,
                  size: 22.sp,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
