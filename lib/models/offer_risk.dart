import 'package:flutter/foundation.dart';

/// What the risk engine wants done with a booking offer.
enum RiskAction {
  /// Nothing sent, or a value this app does not know: no UI change.
  none,

  /// Explicitly fine: no UI change.
  allow,

  /// Ask the driver to verify (a code) before the offer can be accepted.
  challenge,

  /// Mark the offer "flagged for review"; the driver can still accept.
  flag,

  /// The engine blocked it: the server should never send it; no UI change.
  block,
}

/// The optional `risk_action` / `risk_reason` pair on a booking offer.
@immutable
class OfferRisk {
  const OfferRisk(this.action, {this.reason});

  /// No risk information: the offer looks as it always did.
  static const OfferRisk none = OfferRisk(RiskAction.none);

  final RiskAction action;

  /// The server's driver-facing sentence for a challenge ("Unusual pickup
  /// pattern - confirm the passenger's code").
  final String? reason;

  bool get isChallenge => action == RiskAction.challenge;
  bool get isFlag => action == RiskAction.flag;

  /// Reads `risk_action` and `risk_reason` off an offer payload; anything
  /// missing or unrecognised is [none].
  factory OfferRisk.fromJson(Object? json) {
    if (json is! Map) return none;
    final action = switch (json['risk_action']?.toString().trim().toLowerCase()) {
      'allow' => RiskAction.allow,
      'challenge' => RiskAction.challenge,
      'flag' => RiskAction.flag,
      'block' => RiskAction.block,
      _ => RiskAction.none,
    };
    if (action == RiskAction.none) return none;
    final reason = json['risk_reason']?.toString().trim();
    return OfferRisk(
      action,
      reason: (reason == null || reason.isEmpty || reason == 'null') ? null : reason,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OfferRisk && other.action == action && other.reason == reason;

  @override
  int get hashCode => Object.hash(action, reason);

  @override
  String toString() => 'OfferRisk($action, $reason)';
}
