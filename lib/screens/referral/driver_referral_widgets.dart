import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:riden_driver_app/models/driver_rewards.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/money_format.dart';

/// Pieces of the Driver Referral screen, in the app's existing look (sheet
/// surfaces, Poppins via AppTypography, the brand blue).

bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

Color referralSurface(BuildContext c) => _dark(c)
    ? Colors.white.withValues(alpha: 0.07)
    : Colors.white.withValues(alpha: 0.75);

Color _hairline(BuildContext c) => _dark(c)
    ? Colors.white.withValues(alpha: 0.08)
    : Colors.black.withValues(alpha: 0.07);

class ReferralPanel extends StatelessWidget {
  const ReferralPanel({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: referralSurface(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _hairline(context)),
      ),
      child: child,
    );
  }
}

/// The driver's code, big; tapping it copies it.
class ReferralCodeCard extends StatelessWidget {
  const ReferralCodeCard({
    super.key,
    required this.code,
    required this.onCopy,
  });

  final String code;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return ReferralPanel(
      child: Column(
        children: [
          Text(
            'Your referral code',
            style: AppTypography.bodyMedium(context.textSecondary),
          ),
          const SizedBox(height: 10),
          InkWell(
            key: const ValueKey('referral-code'),
            borderRadius: BorderRadius.circular(12),
            onTap: onCopy,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    code,
                    style: AppTypography.h1(
                      context.textPrimary,
                    ).copyWith(letterSpacing: 3),
                  ),
                  const SizedBox(width: 10),
                  Icon(
                    Icons.copy_rounded,
                    size: 20,
                    color: context.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tap to copy',
            style: AppTypography.caption(context.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// "How it works" in three short steps, using the server's numbers.
class ReferralHowItWorks extends StatelessWidget {
  const ReferralHowItWorks({super.key, required this.program});

  final ReferralProgram program;

  static List<String> stepsFor(ReferralProgram p) {
    final rides = '${p.ridesTarget} ${p.ridesTarget == 1 ? 'ride' : 'rides'}';
    final days = p.windowDays > 0
        ? ' within ${p.windowDays} ${p.windowDays == 1 ? 'day' : 'days'}'
        : '';
    final you = formatRewardAmount(p.referrerReward, p.currency);
    final them = formatRewardAmount(p.refereeReward, p.currency);
    return [
      'Share your code with a driver who is new to Riden.',
      'They sign up with it and complete $rides$days.',
      p.refereeReward > 0
          ? 'You get $you, they get $them — added to your weekly payouts.'
          : 'You get $you — added to your weekly payout.',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final steps = stepsFor(program);
    return ReferralPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How it works', style: AppTypography.h3(context.textPrimary)),
          const SizedBox(height: 12),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 12,
                    backgroundColor: RidenColors.primaryBlue,
                    child: Text(
                      '${i + 1}',
                      style: AppTypography.caption(Colors.white),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      steps[i],
                      style: AppTypography.bodyMedium(context.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Earned / pending totals.
class ReferralTotals extends StatelessWidget {
  const ReferralTotals({super.key, required this.program});

  final ReferralProgram program;

  @override
  Widget build(BuildContext context) {
    Widget cell(String label, double value, Key key) => Expanded(
      child: ReferralPanel(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTypography.label(context.textSecondary)),
            const SizedBox(height: 4),
            Text(
              formatMoney(value, program.currency),
              key: key,
              style: AppTypography.priceLarge(
                RidenColors.money(_dark(context)),
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        cell('Earned', program.earnedTotal, const ValueKey('referral-earned')),
        const SizedBox(width: 12),
        cell(
          'Pending',
          program.pendingTotal,
          const ValueKey('referral-pending'),
        ),
      ],
    );
  }
}

Color _statusColor(String status) {
  switch (status.toLowerCase()) {
    case 'earned':
    case 'held':
    case 'payable':
    case 'paid':
      return RidenColors.successGreen;
    case 'under_review':
    case 'flagged':
    case 'capped':
      return const Color(0xFFF0B429);
    case 'expired':
    case 'void':
      return const Color(0xFF8A8FA3);
  }
  return RidenColors.primaryBlue;
}

/// One referred driver: first name, status chip, progress bar, deadline.
class ReferralTile extends StatelessWidget {
  const ReferralTile({super.key, required this.row});

  final ReferralRow row;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(row.status);
    final deadline = row.deadline;
    final open = const {'signed_up', 'active'}.contains(row.status);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ReferralPanel(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    row.firstName,
                    style: AppTypography.bodyLarge(context.textPrimary),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    row.statusLabel,
                    style: AppTypography.caption(
                      color,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: row.progress,
                minHeight: 6,
                backgroundColor: _hairline(context),
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${row.ridesDone} of ${row.ridesTarget} rides',
                    style: AppTypography.bodySmall(context.textSecondary),
                  ),
                ),
                if (deadline != null && open)
                  Text(
                    'Complete by ${DateFormat('MMM d').format(deadline)}',
                    style: AppTypography.bodySmall(context.textSecondary),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ReferralEmptyState extends StatelessWidget {
  const ReferralEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    return ReferralPanel(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      child: Column(
        children: [
          Icon(
            Icons.group_add_outlined,
            size: 40,
            color: context.textSecondary,
          ),
          const SizedBox(height: 10),
          Text(
            'No referrals yet',
            style: AppTypography.h3(context.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            'Drivers who sign up with your code show up here.',
            textAlign: TextAlign.center,
            style: AppTypography.bodyMedium(context.textSecondary),
          ),
        ],
      ),
    );
  }
}
