// P10-03: the backend answers 404 "Ride not found" for one bad/foreign ride id
// (trip_issues/routes.py:_ride). The repo used to treat ANY 404 as "server has
// no trip-issue feature" and hid reporting for every ride for the session.
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/services/trip_issue_repository.dart';

TripIssueRepository repoAnswering(int status, Object? body) => TripIssueRepository(
      get: (u) async => http.Response(body == null ? '' : jsonEncode(body), status),
      post: (u, {Object? body}) async => throw UnimplementedError(),
    );

void main() {
  setUp(() {
    TripIssueFlag.I.resetForTests();
    TripIssueFlag.fetcher = () async => {'trip_issues_enabled': true};
  });

  test('a per-ride 404 does not disable trip issues app-wide', () async {
    expect(await TripIssueFlag.I.enabled(), isTrue);
    final repo = TripIssueRepository(
      get: (u) async => http.Response('[]', 200),
      post: (u, {body}) async =>
          http.Response(jsonEncode({'detail': 'Ride not found'}), 404),
    );
    final r = await repo.submit('stale-ride', category: 'other');
    expect(r.status, TripIssueSubmitStatus.rejected);
    expect(r.message, 'Ride not found');
    expect(await TripIssueFlag.I.enabled(), isTrue,
        reason: 'one ride-not-found 404 hid trip issues for all rides');
  });

  for (final reply in <Object?>[
    null,
    {'detail': 'Not Found'}, // FastAPI: no such route
    {'detail': 'Not found'}, // TRIP_ISSUES_ENABLED=false
  ]) {
    test('a route-missing 404 ($reply) still hides trip issues', () async {
      expect(await TripIssueFlag.I.enabled(), isTrue);
      final repo = TripIssueRepository(
        get: (u) async => http.Response('[]', 200),
        post: (u, {Object? body}) async =>
            http.Response(reply == null ? '' : jsonEncode(reply), 404),
      );
      final r = await repo.submit('ride-1', category: 'other');
      expect(r.status, TripIssueSubmitStatus.unavailable);
      expect(await TripIssueFlag.I.enabled(), isFalse);
    });
  }

  test('405 is always a missing route', () {
    expect(TripIssueRepository.routeMissing(405, 'anything'), isTrue);
    expect(TripIssueRepository.routeMissing(404, {'code': 'X', 'message': 'y'}),
        isFalse);
    expect(TripIssueRepository.routeMissing(409, null), isFalse);
  });

  test('mine(): a route-missing 404 hides, a detail naming a ride does not',
      () async {
    await repoAnswering(404, {'detail': 'Ride not found'}).mine();
    expect(await TripIssueFlag.I.enabled(), isTrue);
    await repoAnswering(404, {'detail': 'Not Found'}).mine();
    expect(await TripIssueFlag.I.enabled(), isFalse);
  });
}
