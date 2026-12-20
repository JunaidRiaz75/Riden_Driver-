import 'package:flutter/material.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

/// The compact card behind the ARSB's quiet banners: a coaching tip, a spoken
/// nudge, "your drive report is ready".
///
/// With no [onTap] the whole card is [IgnorePointer], so it can never get in
/// the way of the map beneath it; with one, the card is tappable.
class ArsbToastCard extends StatelessWidget {
  const ArsbToastCard({
    super.key,
    required this.icon,
    required this.title,
    this.message = '',
    this.accent = RidenColors.accentCyan,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = isDark ? Colors.white : AppColors.textDark;
    final secondary = isDark ? RidenColors.textSecondary : AppColors.textLight;

    final card = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xF2121212) : const Color(0xF2FFFFFF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: accent, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label(primary).copyWith(fontWeight: FontWeight.w600),
                ),
                if (message.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    message,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption(secondary).copyWith(height: 1.35),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null) Icon(Icons.chevron_right_rounded, color: secondary, size: 20),
        ],
      ),
    );

    if (onTap == null) return IgnorePointer(child: card);
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: card);
  }
}
