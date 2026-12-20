import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/services/driver_rewards_repository.dart';

/// A GET /drivers/rewards `ride_bonus`.
Map<String, dynamic> rideBonusJson({
  int done = 3,
  int target = 10,
  num reward = 25,
  String status = 'active',
  String source = 'campaign',
}) => {
  'source': source,
  'id': 'c1',
  'title': 'Ride Bonus',
  'reward': reward,
  'currency': 'CAD',
  'rides_done': done,
  'rides_target': target,
  'ends_at': '2026-12-31T23:59:00Z',
  'status': status,
};

/// A GET /drivers/rewards `referral`.
Map<String, dynamic> referralJson({
  List<Map<String, dynamic>> referrals = const [],
  bool canClaim = false,
}) => {
  'code': 'K7MPX4',
  'share_url': 'https://riden.ca/drive?ref=K7MPX4',
  'share_text': 'Drive with Riden — use my code K7MPX4.',
  'referrer_reward': 50,
  'referee_reward': 25,
  'rides_target': 10,
  'window_days': 60,
  'currency': 'CAD',
  'earned_total': 50,
  'pending_total': 25,
  'referrals': referrals,
  'can_claim': canClaim,
};

Map<String, dynamic> referralRowJson({
  String name = 'Amrit',
  int done = 4,
  String status = 'active',
}) => {
  'first_name': name,
  'rides_done': done,
  'rides_target': 10,
  'status': status,
  'deadline': '2027-01-20T12:00:00Z',
};

http.Response jsonResponse(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status,
        headers: {'content-type': 'application/json; charset=utf-8'});

/// A repository answering GET with [get] (default: [body] with [status]) and
/// POST /drivers/referral/claim with [claim]; records the claim bodies.
class FakeRewardsServer {
  FakeRewardsServer({
    this.body,
    this.status = 200,
    this.claim,
  });

  Object? body;
  int status;
  http.Response Function(String body)? claim;
  int gets = 0;
  final List<String> claims = [];

  late final DriverRewardsRepository repo = DriverRewardsRepository(
    get: (url) async {
      gets++;
      return jsonResponse(body, status);
    },
    post: (url, b) async {
      claims.add(b);
      return claim?.call(b) ?? jsonResponse({'ok': true});
    },
  );
}
