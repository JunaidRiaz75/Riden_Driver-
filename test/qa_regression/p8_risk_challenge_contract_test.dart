// P8 QA repro: risk-challenge client vs API contract (app/services/risk_challenge_service.py).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/services/risk_challenge_repository.dart';

void main() {
  test('P8-4: 410 "already verified" (first response lost, driver retries) is not verified',
      () async {
    final repo = HttpRiskChallengeRepository(
      post: (url, body) async => http.Response(
          jsonEncode({'detail': 'This challenge was already verified'}), 410),
    );
    final out = await repo.verify(rideId: 'r1', code: '1234');
    // Expected: verified (the server holds verified=true). Actual: unavailable,
    // so the driver can only retry until the 30 s countdown declines the offer.
    expect(out, RiskVerifyOutcome.verified);
  });
}
