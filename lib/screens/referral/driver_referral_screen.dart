import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Home_options/driver_rewards_section.dart';
import 'package:riden_driver_app/models/driver_rewards.dart';
import 'package:riden_driver_app/screens/referral/driver_referral_widgets.dart';
import 'package:riden_driver_app/services/driver_rewards_repository.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';
import 'package:share_plus/share_plus.dart';

/// Driver Referral (shown while the server's `referral` program is on for
/// the driver's city): the driver's code (tap to copy), Share, how it works
/// with the server's numbers, earned / pending totals and the drivers who
/// joined with the code (first name and progress only). A new driver who can
/// still add someone else's code gets a "Have a referral code?" box. The
/// driver's own Ride Bonus (e.g. the welcome bonus) shows on top.
class DriverReferralScreen extends StatefulWidget {
  const DriverReferralScreen({super.key, this.repository});

  final DriverRewardsRepository? repository;

  /// Shows a notice ("success" / "error"). Tests swap it.
  @visibleForTesting
  static void Function(bool ok, String title, String message) notice =
      _snackbar;

  /// Copies text to the clipboard. Tests swap it.
  @visibleForTesting
  static Future<void> Function(String text) copy = _clipboard;

  /// Opens the system share sheet. Tests swap it.
  @visibleForTesting
  static Future<void> Function(String text) share = _systemShare;

  static void _snackbar(bool ok, String title, String message) => ok
      ? RidenSnackbar.success(title: title, message: message)
      : RidenSnackbar.error(title: title, message: message);

  static Future<void> _clipboard(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  static Future<void> _systemShare(String text) async {
    await SharePlus.instance.share(ShareParams(text: text));
  }

  static int _open = 0;

  /// True while the screen is on the navigator.
  static bool get isOpen => _open > 0;

  /// Opens the screen, or (already open) makes it re-read.
  static void open() {
    if (isOpen) {
      DriverRewardsRepository.changes.value++;
      return;
    }
    Get.to(() => const DriverReferralScreen());
  }

  @visibleForTesting
  static void resetForTests() {
    notice = _snackbar;
    copy = _clipboard;
    share = _systemShare;
    _open = 0;
  }

  @override
  State<DriverReferralScreen> createState() => _DriverReferralScreenState();
}

class _DriverReferralScreenState extends State<DriverReferralScreen> {
  final TextEditingController _claimController = TextEditingController();
  bool _loading = true;
  bool _claiming = false;
  String? _claimError;

  DriverRewardsRepository get _repo =>
      widget.repository ?? DriverRewardsRepository.I;

  @override
  void initState() {
    super.initState();
    DriverReferralScreen._open++;
    DriverRewardsRepository.changes.addListener(_onPush);
    unawaited(_reload());
  }

  @override
  void dispose() {
    DriverReferralScreen._open--;
    DriverRewardsRepository.changes.removeListener(_onPush);
    _claimController.dispose();
    super.dispose();
  }

  void _onPush() {
    if (mounted) unawaited(_reload());
  }

  Future<void> _reload() async {
    await _repo.fetch(force: true);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _copy(ReferralProgram p) async {
    try {
      await DriverReferralScreen.copy(p.code);
    } catch (_) {}
    DriverReferralScreen.notice(true, 'Code copied', p.code);
  }

  Future<void> _share(ReferralProgram p) async {
    try {
      await DriverReferralScreen.share(p.shareMessage);
    } catch (_) {
      DriverReferralScreen.notice(
        false,
        "Couldn't share",
        'Copy your code and send it instead.',
      );
    }
  }

  Future<void> _claim() async {
    if (_claiming) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _claiming = true;
      _claimError = null;
    });
    final res = await _repo.claim(_claimController.text);
    if (!mounted) return;
    setState(() {
      _claiming = false;
      _claimError = res.ok ? null : res.message;
    });
    if (res.ok) {
      _claimController.clear();
      DriverReferralScreen.notice(
        true,
        'Referral code added',
        'Your welcome bonus progress shows here.',
      );
    } else {
      DriverReferralScreen.notice(
        false,
        "Couldn't add the code",
        res.message ?? DriverRewardsRepository.genericClaimMessage,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? RidenColors.backgroundBase : AppColors.lightBackground;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: context.textPrimary,
        elevation: 0,
        title: Text(
          'Driver Referral',
          style: AppTypography.h3(context.textPrimary),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ValueListenableBuilder<DriverRewards?>(
          valueListenable: _repo.current,
          builder: (context, rewards, _) {
            if (_loading && rewards == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: _content(rewards),
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _content(DriverRewards? rewards) {
    final bonus = rewards?.rideBonus;
    final p = rewards?.referral;
    return [
      if (bonus != null) ...[
        RideBonusCard(bonus: bonus),
        const SizedBox(height: 16),
      ],
      if (p == null)
        ReferralPanel(
          key: const ValueKey('referral-unavailable'),
          child: Text(
            "Driver referrals aren't available right now.",
            textAlign: TextAlign.center,
            style: AppTypography.bodyMedium(context.textSecondary),
          ),
        )
      else ...[
        if (p.referredBy != null) ...[
          Text(
            'You joined with ${p.referredBy}\'s code.',
            key: const ValueKey('referral-referred-by'),
            style: AppTypography.bodyMedium(context.textSecondary),
          ),
          const SizedBox(height: 12),
        ],
        // Program switched off with referrals still in flight: no code or
        // link to hand out, only the list and totals.
        if (p.canShare) ...[
          ReferralCodeCard(code: p.code, onCopy: () => _copy(p)),
          const SizedBox(height: 14),
          RidenPrimaryButton(
            key: const ValueKey('referral-share'),
            text: 'Share your code',
            onTap: () => _share(p),
          ),
        ] else
          ReferralPanel(
            key: const ValueKey('referral-paused'),
            child: Text(
              'New referrals are paused. Drivers who already joined with '
              'your code still count.',
              style: AppTypography.bodyMedium(context.textSecondary),
            ),
          ),
        if (p.canClaim) ...[const SizedBox(height: 16), _claimBox()],
        const SizedBox(height: 16),
        if (p.canShare) ...[
          ReferralHowItWorks(program: p),
          const SizedBox(height: 16),
        ],
        ReferralTotals(program: p),
        const SizedBox(height: 20),
        Text(
          'Your referrals',
          style: AppTypography.h3(context.textPrimary),
        ),
        const SizedBox(height: 10),
        if (p.referrals.isEmpty)
          const ReferralEmptyState(key: ValueKey('referral-empty'))
        else
          for (final row in p.referrals) ReferralTile(row: row),
      ],
    ];
  }

  Widget _claimBox() {
    return ReferralPanel(
      key: const ValueKey('referral-claim'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Have a referral code?',
            style: AppTypography.bodyLarge(context.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            'Add the code of the driver who invited you.',
            style: AppTypography.bodySmall(context.textSecondary),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('referral-claim-field'),
                  controller: _claimController,
                  textCapitalization: TextCapitalization.characters,
                  style: AppTypography.bodyLarge(context.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Referral code',
                    isDense: true,
                    filled: true,
                    fillColor: referralSurface(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onSubmitted: (_) => _claim(),
                ),
              ),
              const SizedBox(width: 10),
              TextButton(
                key: const ValueKey('referral-claim-apply'),
                onPressed: _claiming ? null : _claim,
                child: _claiming
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Apply'),
              ),
            ],
          ),
          if (_claimError != null) ...[
            const SizedBox(height: 8),
            Text(
              _claimError!,
              key: const ValueKey('referral-claim-error'),
              style: AppTypography.bodySmall(const Color(0xFFE0263A)),
            ),
          ],
        ],
      ),
    );
  }
}
