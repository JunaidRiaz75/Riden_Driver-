import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/services/risk_challenge_repository.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status);

void main() {
  HttpRiskChallengeRepository repo(Future<http.Response> Function(Uri, Object) post) =>
      HttpRiskChallengeRepository(post: post);

  test('posts {"code": ...} to /driver-rides/{id}/risk-challenge/verify', () async {
    Uri? url;
    Object? sent;
    final r = repo((u, b) async {
      url = u;
      sent = b;
      return _json({'verified': true});
    });
    expect(await r.verify(rideId: 'r1', code: '1234'), RiskVerifyOutcome.verified);
    expect(url!.path, endsWith('/driver-rides/r1/risk-challenge/verify'));
    expect(jsonDecode(sent! as String), {'code': '1234'});
  });

  test('200 {"verified": false} is incorrect', () async {
    expect(await repo((_, _) async => _json({'verified': false})).verify(rideId: 'r', code: '0000'), RiskVerifyOutcome.incorrect);
  });

  test('an empty or unreadable 200 body counts as verified', () async {
    expect(await repo((_, _) async => http.Response('', 200)).verify(rideId: 'r', code: '1'), RiskVerifyOutcome.verified);
    expect(await repo((_, _) async => http.Response('ok', 200)).verify(rideId: 'r', code: '1'), RiskVerifyOutcome.verified);
    expect(await repo((_, _) async => _json({'status': 'ok'})).verify(rideId: 'r', code: '1'), RiskVerifyOutcome.verified);
  });

  for (final status in [400, 403, 422]) {
    test('HTTP $status is an incorrect code', () async {
      expect(await repo((_, _) async => _json({}, status)).verify(rideId: 'r', code: '1'), RiskVerifyOutcome.incorrect);
    });
  }

  for (final status in [401, 404, 409, 429, 500, 503]) {
    test('HTTP $status is "unavailable" (no attempt is used)', () async {
      expect(await repo((_, _) async => _json({}, status)).verify(rideId: 'r', code: '1'), RiskVerifyOutcome.unavailable);
    });
  }

  test('a thrown error is unavailable', () async {
    expect(await repo((_, _) async => throw const FormatException('x')).verify(rideId: 'r', code: '1'), RiskVerifyOutcome.unavailable);
  });
}
