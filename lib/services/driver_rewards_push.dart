import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/screens/referral/driver_referral_screen.dart';
import 'package:riden_driver_app/services/driver_rewards_repository.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// Driver Referral / Ride Bonus pushes from the server:
///
///  * `referral_joined`           — "(first name) joined with your code";
///  * `referral_progress`         — "(first name) is halfway (5 of 10 rides)";
///  * `referral_earned`           — "You earned $50 — it's on your next payout";
///  * `referral_welcome_progress` / `referral_welcome_earned` — the referred
///    driver's own welcome bonus;
///  * `ride_bonus_earned`         — a Ride Bonus campaign was unlocked.
///
/// Every one re-reads the rewards (the Home Options card / row and an open
/// referral screen update). Foreground: a short notice with the push's own
/// text. A tap (or a cold start from it) opens the Driver Referral screen.
/// The data carries ids only (`referral_id` / `campaign_id`); nothing logged
/// beyond the kind.
class DriverRewardsPush {
  const DriverRewardsPush._();

  static const Set<String> kinds = {
    'referral_joined',
    'referral_progress',
    'referral_earned',
    'referral_welcome_progress',
    'referral_welcome_earned',
    'ride_bonus_earned',
    'ride_bonus_progress',
  };

  static bool isKind(String kind) => kinds.contains(kind);

  /// Opens the referral screen. Tests swap it.
  @visibleForTesting
  static void Function() openScreen = DriverReferralScreen.open;

  /// The foreground notice. Tests swap it.
  @visibleForTesting
  static void Function(String title, String message) notice = _snackbar;

  static void _snackbar(String title, String message) {
    RidenSnackbar.success(title: title, message: message, playFeedback: false);
    RidenSnackbar.playStatusChangeSound();
  }

  static String _defaultTitle(String kind) => kind.startsWith('ride_bonus')
      ? 'Ride Bonus'
      : kind.startsWith('referral_welcome')
      ? 'Welcome bonus'
      : 'Driver Referral';

  /// Returns true when [data] was one of these. [opened] is a tap on the
  /// notification (or a cold start from it).
  static bool handle(
    Map<String, dynamic> data, {
    required bool opened,
    String? title,
    String? body,
  }) {
    final kind = (data['type'] ?? data['event'] ?? '').toString().trim();
    if (!isKind(kind)) return false;
    debugPrint('[rewards] push $kind${opened ? ' (opened)' : ''}');
    DriverRewardsRepository.changes.value++;
    try {
      DriverRewardsRepository.I.fetch(force: true);
    } catch (_) {}
    if (opened) {
      try {
        openScreen();
      } catch (_) {}
      return true;
    }
    final heading = (title ?? '').trim();
    final text = (body ?? '').trim();
    try {
      notice(
        heading.isNotEmpty ? heading : _defaultTitle(kind),
        text.isNotEmpty ? text : 'Your rewards were updated.',
      );
    } catch (_) {}
    return true;
  }

  @visibleForTesting
  static void resetForTests() {
    notice = _snackbar;
    openScreen = DriverReferralScreen.open;
  }
}
