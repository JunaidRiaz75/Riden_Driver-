import 'package:flutter/material.dart';
import 'package:riden_driver_app/chat/chat_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';

/// Who is speaking in a support bubble, for the label above it. Null means
/// "no label" (today's look: drivers' own messages and unlabelled replies).
class SupportSender {
  final String name;
  final String? suffix;

  /// Shows the app's plain support avatar next to the name.
  final bool avatar;
  const SupportSender(this.name, this.suffix, this.avatar);
}

const String _brand = 'Riden Support';

/// AI and automated messages are plain "Riden Support" (the driver app never
/// says "AI" or "Automated"); staff -> "{first name} · Riden Support"
/// (fallback "Riden Support").
SupportSender? supportSenderFor(ChatMessage m) {
  if (m.isAi || m.isAutomated) return const SupportSender(_brand, null, true);
  if (m.isStaff) {
    final first = m.senderName.split(RegExp(r'\s+')).first;
    return first.isEmpty
        ? const SupportSender(_brand, null, false)
        : SupportSender(first, _brand, false);
  }
  return null;
}

/// Small support avatar + bold name (+ " · Riden Support" for staff).
class SupportSenderLabel extends StatelessWidget {
  final SupportSender sender;
  final Color nameColor;
  final Color mutedColor;
  const SupportSenderLabel({
    super.key,
    required this.sender,
    required this.nameColor,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: 2.w, bottom: 4.h),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sender.avatar) ...[
            Container(
              key: const ValueKey('support-avatar'),
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: RidenColors.primaryBlue.withValues(alpha: 0.15),
              ),
              child: Icon(Icons.support_agent,
                  size: 12, color: RidenColors.primaryBlue),
            ),
            SizedBox(width: 6.w),
          ],
          Flexible(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: sender.name,
                  style: AppTypography.caption(nameColor)
                      .copyWith(fontWeight: FontWeight.w600),
                ),
                if (sender.suffix != null)
                  TextSpan(
                    text: ' · ${sender.suffix}',
                    style: AppTypography.caption(mutedColor),
                  ),
              ]),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// "✓ label" chips under an AI bubble. Failed / pending actions are muted.
/// Discount actions are never shown to drivers.
class AiActionChips extends StatelessWidget {
  final List<AiAction> actions;
  const AiActionChips({super.key, required this.actions});

  @override
  Widget build(BuildContext context) {
    final shown = actions.where((a) => !a.isDiscount).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 7.h),
      child: Wrap(
        spacing: 5,
        runSpacing: 5,
        children: [for (final a in shown) _chip(context, a)],
      ),
    );
  }

  Widget _chip(BuildContext context, AiAction a) {
    final muted = a.isMuted;
    final base = muted ? Colors.grey : const Color(0xFF34C759);
    final text = muted ? Colors.grey : const Color(0xFF2E9E50);
    return Container(
      key: ValueKey('ai-chip-${a.label}'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: base.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: base.withValues(alpha: 0.38)),
      ),
      child: Text(
        muted ? a.label : '✓ ${a.label}',
        style: AppTypography.caption(
          text,
        ).copyWith(fontWeight: FontWeight.w500),
      ),
    );
  }
}

/// "Talk to a person" link under the input, or the local confirmation line.
class TalkToPersonRow extends StatelessWidget {
  final bool requested;
  final bool busy;
  final VoidCallback onTap;
  final Color color;
  const TalkToPersonRow({
    super.key,
    required this.requested,
    required this.busy,
    required this.onTap,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    if (requested) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 8.h),
      child: Center(
        child: GestureDetector(
          key: const ValueKey('talk-to-person'),
          behavior: HitTestBehavior.opaque,
          onTap: busy ? null : onTap,
          child: Text(
            'Talk to a person',
            style: AppTypography.caption(
              color,
            ).copyWith(decoration: TextDecoration.underline),
          ),
        ),
      ),
    );
  }
}
