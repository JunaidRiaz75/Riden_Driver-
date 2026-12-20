import 'package:flutter/material.dart';
import 'package:riden_driver_app/services/ride_check_prompt.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

/// The "Everything OK?" card shown by [RideCheckPrompt] on the ArsbTopLayer.
///
/// Big text and two large buttons so it can be answered with a glance and a
/// thumb, but it is a banner, not a dialog: nothing behind it is dimmed or
/// blocked, and the map / turn prompts / ride sheet stay usable.
class RideCheckBanner extends StatelessWidget {
  const RideCheckBanner({
    super.key,
    required this.check,
    required this.onAllGood,
    required this.onNeedHelp,
  });

  final RideCheck check;
  final VoidCallback onAllGood;
  final VoidCallback onNeedHelp;

  static const Color _amber = Color(0xFFF5A623);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;

    return Semantics(
      container: true,
      liveRegion: true,
      label: rideCheckTitle,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xF5121212) : const Color(0xF5FFFFFF),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _amber.withValues(alpha: 0.6), width: 1.4),
          boxShadow: [
            BoxShadow(
              color: _amber.withValues(alpha: 0.22),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _amber.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.health_and_safety_outlined, color: _amber, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    rideCheckTitle,
                    style: AppTypography.bodyLarge(primary)
                        .copyWith(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              rideCheckMessage(check),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyMedium(secondary).copyWith(height: 1.35),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _BigButton(
                    key: const ValueKey('ride_check_ok'),
                    label: rideCheckOkLabel,
                    background: isDark ? const Color(0xFF2A2A2A) : const Color(0xFFEDEDED),
                    foreground: primary,
                    onTap: onAllGood,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _BigButton(
                    key: const ValueKey('ride_check_help'),
                    label: rideCheckHelpLabel,
                    background: RidenColors.brandRed,
                    foreground: Colors.white,
                    onTap: onNeedHelp,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyLarge(foreground)
                  .copyWith(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }
}
