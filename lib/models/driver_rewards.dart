import 'package:riden_driver_app/utils/money_format.dart';

/// A reward amount as the rewards UI shows it: whole amounts without cents
/// ("C$25", "C$50"), anything else as usual ("C$12.50").
String formatRewardAmount(num value, String? currency) {
  if (value == value.roundToDouble()) {
    return '${moneySymbol(currency)}${value.toInt()}';
  }
  return formatMoney(value, currency);
}

/// GET /drivers/rewards: the driver's Ride Bonus (a campaign, or the welcome
/// bonus of a referred driver) and their Driver Referral program. Either part
/// is null when it is switched off (globally or for the driver's city) or the
/// driver isn't eligible — the app then shows nothing for it.
class DriverRewards {
  const DriverRewards({this.rideBonus, this.referral});

  final RideBonus? rideBonus;
  final ReferralProgram? referral;

  bool get isEmpty => rideBonus == null && referral == null;

  static DriverRewards fromJson(Object? json) {
    if (json is! Map) return const DriverRewards();
    return DriverRewards(
      rideBonus: RideBonus.tryParse(json['ride_bonus']),
      referral: ReferralProgram.tryParse(json['referral']),
    );
  }
}

double _num(Object? v) {
  if (v is num) return v.toDouble();
  return double.tryParse(v?.toString() ?? '') ?? 0;
}

int _int(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '') ?? 0;
}

String _str(Object? v) => v?.toString().trim() ?? '';

DateTime? _date(Object? v) {
  final s = _str(v);
  if (s.isEmpty) return null;
  return DateTime.tryParse(s)?.toLocal();
}

/// `ride_bonus`: one active bonus — "N more rides to unlock" a reward.
class RideBonus {
  const RideBonus({
    required this.source,
    required this.id,
    required this.title,
    required this.reward,
    required this.currency,
    required this.ridesDone,
    required this.ridesTarget,
    this.endsAt,
    this.status = '',
  });

  /// "welcome" (a referred driver's welcome bonus) or "campaign".
  final String source;
  final String id;
  final String title;
  final double reward;
  final String? currency;
  final int ridesDone;
  final int ridesTarget;
  final DateTime? endsAt;
  final String status;

  static const Set<String> _doneStatuses = {
    'earned',
    'held',
    'payable',
    'paid',
    'completed',
  };

  /// The target is reached: the reward is on its way to the next payout.
  bool get unlocked =>
      _doneStatuses.contains(status.toLowerCase()) ||
      (ridesTarget > 0 && ridesDone >= ridesTarget);

  int get ridesLeft => (ridesTarget - ridesDone).clamp(0, ridesTarget);

  /// 0..1 along the slider.
  double get progress =>
      ridesTarget <= 0 ? 0 : (ridesDone / ridesTarget).clamp(0.0, 1.0);

  static RideBonus? tryParse(Object? json) {
    if (json is! Map) return null;
    final target = _int(json['rides_target']);
    if (target <= 0) return null;
    final title = _str(json['title']);
    final currency = _str(json['currency']);
    return RideBonus(
      source: _str(json['source']),
      id: _str(json['id']),
      title: title.isEmpty ? 'Ride Bonus' : title,
      reward: _num(json['reward']),
      currency: currency.isEmpty ? null : currency,
      ridesDone: _int(json['rides_done']).clamp(0, target),
      ridesTarget: target,
      endsAt: _date(json['ends_at']),
      status: _str(json['status']),
    );
  }
}

/// `referral`: the driver's own code and the drivers who joined with it.
class ReferralProgram {
  const ReferralProgram({
    required this.code,
    required this.shareUrl,
    required this.shareText,
    required this.referrerReward,
    required this.refereeReward,
    required this.ridesTarget,
    required this.windowDays,
    required this.currency,
    required this.earnedTotal,
    required this.pendingTotal,
    required this.referrals,
    this.canClaim = false,
    this.referredBy,
  });

  final String code;
  final String shareUrl;
  final String shareText;
  final double referrerReward;
  final double refereeReward;
  final int ridesTarget;
  final int windowDays;
  final String? currency;
  final double earnedTotal;
  final double pendingTotal;
  final List<ReferralRow> referrals;

  /// A new driver who can still add someone else's code (server decides:
  /// within the grace period, no completed ride, no code yet).
  final bool canClaim;

  /// First name of the driver whose code this driver joined with, if any.
  final String? referredBy;

  /// False when the program was switched off but referrals are still in
  /// flight: the server sends no code / link then, only the list and totals.
  bool get canShare => code.isNotEmpty;

  /// What the share sheet sends: the server's text plus the link (once).
  String get shareMessage {
    if (shareUrl.isEmpty || shareText.contains(shareUrl)) return shareText;
    if (shareText.isEmpty) return shareUrl;
    return '$shareText $shareUrl';
  }

  static ReferralProgram? tryParse(Object? json) {
    if (json is! Map) return null;
    final code = _str(json['code']);
    final referredBy = _str(json['referred_by']);
    final currency = _str(json['currency']);
    final rows = json['referrals'];
    return ReferralProgram(
      code: code,
      shareUrl: _str(json['share_url']),
      shareText: _str(json['share_text']),
      referrerReward: _num(json['referrer_reward']),
      refereeReward: _num(json['referee_reward']),
      ridesTarget: _int(json['rides_target']),
      windowDays: _int(json['window_days']),
      currency: currency.isEmpty ? null : currency,
      earnedTotal: _num(json['earned_total']),
      pendingTotal: _num(json['pending_total']),
      referrals: rows is List
          ? rows.map(ReferralRow.tryParse).whereType<ReferralRow>().toList()
          : const [],
      canClaim: json['can_claim'] == true,
      referredBy: referredBy.isEmpty ? null : referredBy,
    );
  }
}

/// One referred driver: first name and progress only (no contact details).
class ReferralRow {
  const ReferralRow({
    required this.firstName,
    required this.ridesDone,
    required this.ridesTarget,
    required this.status,
    this.deadline,
  });

  final String firstName;
  final int ridesDone;
  final int ridesTarget;
  final String status;
  final DateTime? deadline;

  double get progress =>
      ridesTarget <= 0 ? 0 : (ridesDone / ridesTarget).clamp(0.0, 1.0);

  /// The chip's words for the server's lifecycle state.
  String get statusLabel {
    switch (status.toLowerCase()) {
      case 'signed_up':
        return 'Signed up';
      case 'active':
        return 'In progress';
      case 'earned':
      case 'held':
      case 'payable':
        return 'Earned';
      case 'paid':
        return 'Paid';
      case 'expired':
        return 'Expired';
      case 'void':
        return 'Cancelled';
      case 'under_review':
      case 'flagged':
      case 'capped':
        return 'Under review';
    }
    return status.isEmpty ? 'Pending' : status.replaceAll('_', ' ');
  }

  static ReferralRow? tryParse(Object? json) {
    if (json is! Map) return null;
    final name = _str(json['first_name']);
    return ReferralRow(
      firstName: name.isEmpty ? 'Driver' : name,
      ridesDone: _int(json['rides_done']),
      ridesTarget: _int(json['rides_target']),
      status: _str(json['status']),
      deadline: _date(json['deadline']),
    );
  }
}
