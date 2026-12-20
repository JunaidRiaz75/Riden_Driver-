import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:riden_driver_app/models/driver_rewards.dart';
import 'package:riden_driver_app/screens/referral/driver_referral_screen.dart';
import 'package:riden_driver_app/services/driver_rewards_repository.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';

/// The design's gold, used for the Ride Bonus card only.
class RideBonusGold {
  const RideBonusGold._();
  static const Color gold = Color(0xFFC9A54C);
  static const Color goldDeep = Color(0xFFB08A2E);
  static const Color goldLight = Color(0xFFE4C977);
  static const Color brown = Color(0xFF7A5A12);
  static const Color ink = Color(0xFF3B2E0F);
}

/// Listens to [DriverRewardsRepository.current] and asks for a fresh answer
/// when it appears (and on a rewards push). Builds nothing while there is
/// nothing to show — an older server, a part switched off, no answer yet.
class _RewardsListener extends StatefulWidget {
  const _RewardsListener({required this.repository, required this.builder});

  final DriverRewardsRepository? repository;
  final Widget Function(BuildContext context, DriverRewards? rewards) builder;

  @override
  State<_RewardsListener> createState() => _RewardsListenerState();
}

class _RewardsListenerState extends State<_RewardsListener> {
  DriverRewardsRepository get _repo =>
      widget.repository ?? DriverRewardsRepository.I;

  @override
  void initState() {
    super.initState();
    DriverRewardsRepository.changes.addListener(_onPush);
    unawaited(_repo.fetch());
  }

  @override
  void dispose() {
    DriverRewardsRepository.changes.removeListener(_onPush);
    super.dispose();
  }

  void _onPush() => unawaited(_repo.fetch(force: true));

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DriverRewards?>(
      valueListenable: _repo.current,
      builder: (context, rewards, _) => widget.builder(context, rewards),
    );
  }
}

/// The gold Ride Bonus card plus the gap below it — only while the server
/// returns a `ride_bonus`.
class RideBonusSlot extends StatelessWidget {
  const RideBonusSlot({super.key, this.repository});

  final DriverRewardsRepository? repository;

  @override
  Widget build(BuildContext context) {
    return _RewardsListener(
      repository: repository,
      builder: (context, rewards) {
        final bonus = rewards?.rideBonus;
        if (bonus == null) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.only(bottom: 20.h),
          child: RideBonusCard(bonus: bonus),
        );
      },
    );
  }
}

/// The "Driver Referral >" row (with its gap above) — only while the server
/// returns a `referral`.
class DriverReferralSlot extends StatelessWidget {
  const DriverReferralSlot({super.key, this.repository, this.onTap});

  final DriverRewardsRepository? repository;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return _RewardsListener(
      repository: repository,
      builder: (context, rewards) {
        if (rewards?.referral == null) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.only(top: 16.h),
          child: DriverReferralRow(onTap: onTap ?? DriverReferralScreen.open),
        );
      },
    );
  }
}

class RideBonusCard extends StatelessWidget {
  const RideBonusCard({super.key, required this.bonus});

  final RideBonus bonus;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : RideBonusGold.ink;
    final soft = dark ? RideBonusGold.goldLight : RideBonusGold.brown;
    final left = bonus.ridesLeft;
    final subtitle = bonus.unlocked
        ? 'Unlocked — on your next payout'
        : '$left more ${left == 1 ? 'ride' : 'rides'} to unlock';
    return Container(
      key: const ValueKey('home-options-ride-bonus'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24.r),
        border: Border.all(
          color: RideBonusGold.gold.withValues(alpha: dark ? 0.7 : 0.55),
        ),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF241F3A), Color(0xFF4A3A14)]
              : const [Color(0xFFF4F3F1), Color(0xFFF6EBCB), Color(0xFFF0D69B)],
        ),
        boxShadow: [
          BoxShadow(
            color: RideBonusGold.gold.withValues(alpha: dark ? 0.18 : 0.22),
            blurRadius: 18.r,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(22.w, 22.h, 22.w, 18.h),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 52.r,
                height: 52.r,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14.r),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [RideBonusGold.goldLight, RideBonusGold.gold],
                  ),
                ),
                child: Icon(
                  Icons.card_giftcard_rounded,
                  color: RideBonusGold.ink,
                  size: 26.sp,
                ),
              ),
              SizedBox(width: 14.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(bonus.title, style: AppTypography.h3(ink)),
                    SizedBox(height: 2.h),
                    Text(
                      subtitle,
                      key: const ValueKey('ride-bonus-subtitle'),
                      style: AppTypography.bodyMedium(soft),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatRewardAmount(bonus.reward, bonus.currency),
                    key: const ValueKey('ride-bonus-amount'),
                    style: AppTypography.h1(
                      dark ? RideBonusGold.goldLight : RideBonusGold.brown,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text('bonus', style: AppTypography.bodySmall(soft)),
                ],
              ),
            ],
          ),
          SizedBox(height: 18.h),
          _GoldSlider(value: bonus.progress, dark: dark),
          SizedBox(height: 10.h),
          Row(
            children: [
              Text('0', style: AppTypography.bodySmall(soft)),
              Expanded(
                child: Text(
                  '${bonus.ridesDone} of ${bonus.ridesTarget} rides completed',
                  key: const ValueKey('ride-bonus-progress'),
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall(
                    ink,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text('${bonus.ridesTarget}', style: AppTypography.bodySmall(soft)),
            ],
          ),
        ],
      ),
    );
  }
}

/// The design's gold progress "slider": a track, a gold fill and a round
/// white thumb at the current point. Read-only.
class _GoldSlider extends StatelessWidget {
  const _GoldSlider({required this.value, required this.dark});

  final double value;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final thumb = 22.r;
    final track = 10.r;
    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth;
        final x = (width - thumb) * value;
        return SizedBox(
          height: thumb,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: track,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(track),
                  color: dark
                      ? Colors.white.withValues(alpha: 0.12)
                      : const Color(0xFFEADFB6),
                ),
              ),
              Container(
                width: x + thumb / 2,
                height: track,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(track),
                  gradient: const LinearGradient(
                    colors: [RideBonusGold.goldLight, RideBonusGold.goldDeep],
                  ),
                ),
              ),
              Positioned(
                left: x,
                child: Container(
                  key: const ValueKey('ride-bonus-thumb'),
                  width: thumb,
                  height: thumb,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                    border: Border.all(color: RideBonusGold.gold, width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// "Driver Referral >" — styled like the sheet's Way Bill / Earning buttons.
class DriverReferralRow extends StatelessWidget {
  const DriverReferralRow({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : Colors.black;
    return GlassContainer(
      key: const ValueKey('home-options-driver-referral'),
      radius: 16,
      backgroundColor: Colors.white.withValues(alpha: 0.05),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.mediumImpact();
            onTap();
          },
          borderRadius: BorderRadius.circular(16.r),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 18.h),
            child: Row(
              children: [
                Icon(Icons.person_add_alt_outlined, color: fg, size: 24.sp),
                SizedBox(width: 12.w),
                Expanded(
                  child: Text(
                    'Driver Referral',
                    style: AppTypography.button(fg),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: fg, size: 24.sp),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
