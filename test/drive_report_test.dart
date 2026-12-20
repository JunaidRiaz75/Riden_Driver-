import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/models/drive_report.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';

import 'support/fake_timers.dart';

const fullJson = {
  'ready': true,
  'ride_id': 'r1',
  'safety_score': 87,
  'components': {
    'speed_compliance': 92,
    'smooth_driving': 81.5,
    'checkin_responsiveness': 100,
    'geofence_compliance': 76,
  },
  'strength': 'smooth_driving',
  'improvement': 'Keep a little more distance',
  'trend_vs_30d': 3.5,
  'coaching_suggestions': ['Brake earlier for red lights.', 'Ease off at the schoolyard.'],
  'summary': 'A calm, steady drive.',
  'stats': {'distance_km': 12.4, 'duration_min': 33, 'earnings_cad': 18.75, 'tip_cad': 3},
};

DriveReport parse(Map<String, dynamic> j) => DriveReport.fromJson(j);

DriveReport readyReport({String rideId = 'r1', int? score = 80}) =>
    DriveReport(ready: true, rideId: rideId, safetyScore: score);

DriveReport notReady({int? retryAfter, String rideId = 'r1'}) =>
    DriveReport(ready: false, rideId: rideId, retryAfterS: retryAfter);

/// Scripted answers to GET /rides/{id}/drive-report.
class FakeFetcher {
  FakeFetcher(List<Object> script) : script = [...script];

  final List<Object> script;
  int calls = 0;
  final List<String> rides = [];

  Future<DriveReportFetch> call(String rideId) async {
    calls++;
    rides.add(rideId);
    if (script.isEmpty) throw StateError('no scripted answer left');
    final next = script.length == 1 ? script.first : script.removeAt(0);
    if (next is DriveReportFetch) return next;
    if (next is DriveReport) return DriveReportFetched(next);
    throw next;
  }
}

class PollHarness {
  PollHarness(List<Object> script, {Duration? maxWait})
      : fetcher = FakeFetcher(script),
        clock = FakeClock() {
    timers = FakeTimers(clock: clock);
    // Uses the service's own default cap unless a test overrides it.
    service = maxWait == null
        ? DriveReportService.custom(fetch: fetcher.call, timer: timers.create, now: clock.call)
        : DriveReportService.custom(fetch: fetcher.call, timer: timers.create, now: clock.call, maxWait: maxWait);
  }

  final FakeFetcher fetcher;
  final FakeClock clock;
  late final FakeTimers timers;
  late final DriveReportService service;

  Future<void> settle() => pumpEventQueue();

  Future<void> fireWait() async {
    expect(timers.fireFirst(), isTrue, reason: 'expected the poll to be waiting');
    await settle();
  }
}

void main() {
  group('DriveReport.fromJson', () {
    test('parses the full contract', () {
      final r = parse(fullJson);
      expect(r.ready, isTrue);
      expect(r.rideId, 'r1');
      expect(r.safetyScore, 87);
      expect(r.hasScore, isTrue);
      expect(r.components.speedCompliance, 92);
      expect(r.components.smoothDriving, 81.5);
      expect(r.components.checkinResponsiveness, 100);
      expect(r.components.geofenceCompliance, 76);
      expect(r.components.isEmpty, isFalse);
      expect(r.strength, 'smooth_driving');
      expect(r.improvement, 'Keep a little more distance');
      expect(r.trendDelta, 3.5);
      expect(r.coachingSuggestions, ['Brake earlier for red lights.', 'Ease off at the schoolyard.']);
      expect(r.summary, 'A calm, steady drive.');
      expect(r.stats.distanceKm, 12.4);
      expect(r.stats.durationMin, 33);
      expect(r.stats.earningsCad, 18.75);
      expect(r.stats.tipCad, 3);
    });

    test('unavailable is read', () {
      expect(parse({'ready': false, 'unavailable': true}).unavailable, isTrue);
      expect(parse({'ready': false}).unavailable, isFalse);
      expect(parse({'ready': false, 'unavailable': 'yes'}).unavailable, isFalse);
    });

    test('a report that is not ready yet carries the retry hint and no score', () {
      final r = parse({'ready': false, 'retry_after_s': 25, 'ride_id': 'r2', 'safety_score': null});
      expect(r.ready, isFalse);
      expect(r.retryAfterS, 25);
      expect(r.safetyScore, isNull);
      expect(r.hasScore, isFalse);
      expect(r.band, isNull);
      expect(r.coachingSuggestions, isEmpty);
      expect(r.components.isEmpty, isTrue);
    });

    test('the score is rounded and kept within 0..100', () {
      expect(parse({'safety_score': 87.6}).safetyScore, 88);
      expect(parse({'safety_score': 101}).safetyScore, 100);
      expect(parse({'safety_score': 1000}).safetyScore, 100);
      expect(parse({'safety_score': -5}).safetyScore, 0);
      expect(parse({'safety_score': 0}).safetyScore, 0);
      expect(parse({'safety_score': '90'}).safetyScore, 90);
    });

    test('an unusable score is no score, not zero', () {
      for (final v in [null, 'abc', '', true, <int>[], double.nan.toString()]) {
        expect(parse({'safety_score': v}).safetyScore, isNull, reason: 'score=$v');
      }
    });

    test('a missing "ready" falls back to whether there is a score', () {
      expect(parse({'safety_score': 80}).ready, isTrue);
      expect(parse({}).ready, isFalse);
      expect(parse({'ready': false, 'safety_score': 80}).ready, isFalse);
    });

    test('component scores are clamped and may be missing', () {
      final c = parse({
        'components': {'speed_compliance': 150, 'smooth_driving': -4, 'geofence_compliance': '88'},
      }).components;
      expect(c.speedCompliance, 100);
      expect(c.smoothDriving, 0);
      expect(c.checkinResponsiveness, isNull);
      expect(c.geofenceCompliance, 88);
    });

    test('a non-object "components" or "stats" is simply empty', () {
      final r = parse({'components': 'nope', 'stats': [1, 2]});
      expect(r.components.isEmpty, isTrue);
      expect(r.stats.distanceKm, isNull);
    });

    test('the 30-day trend may be a number, a numeric string or words', () {
      expect(parse({'trend_vs_30d': 4}).trendDelta, 4);
      expect(parse({'trend_vs_30d': '-2'}).trendDelta, -2);
      final words = parse({'trend_vs_30d': 'up on your average'});
      expect(words.trendDelta, isNull);
      expect(words.trendText, 'up on your average');
      expect(parse({}).trendDelta, isNull);
      expect(parse({}).trendText, isEmpty);
    });

    test('coaching suggestions are cleaned', () {
      expect(parse({'coaching_suggestions': 'not a list'}).coachingSuggestions, isEmpty);
      expect(
        parse({'coaching_suggestions': ['  one  ', '', '   ', null, 2]}).coachingSuggestions,
        ['one', '2'],
      );
    });

    test('an empty object parses without throwing', () {
      final r = parse({});
      expect(r.rideId, isEmpty);
      expect(r.summary, isEmpty);
    });

    test('stats accept numeric strings', () {
      final s = parse({
        'stats': {'distance_km': '5.5', 'duration_min': '20', 'earnings_cad': 'x'},
      }).stats;
      expect(s.distanceKm, 5.5);
      expect(s.durationMin, 20);
      expect(s.earningsCad, isNull);
    });
  });

  group('tone', () {
    test('score bands', () {
      expect(safetyBandFor(100), SafetyBand.excellent);
      expect(safetyBandFor(90), SafetyBand.excellent);
      expect(safetyBandFor(89), SafetyBand.great);
      expect(safetyBandFor(75), SafetyBand.great);
      expect(safetyBandFor(74), SafetyBand.good);
      expect(safetyBandFor(60), SafetyBand.good);
      expect(safetyBandFor(59), SafetyBand.building);
      expect(safetyBandFor(0), SafetyBand.building);
    });

    test('no band is worded negatively', () {
      for (final band in SafetyBand.values) {
        final label = safetyBandLabel(band).toLowerCase();
        for (final bad in ['poor', 'bad', 'unsafe', 'dangerous', 'fail', 'warning', 'low']) {
          expect(label, isNot(contains(bad)), reason: '$band -> "$label"');
        }
      }
      expect(safetyBandLabel(SafetyBand.building), 'Room to grow');
    });

    test('keys become words, free text is left alone', () {
      expect(humanizeReportKey('smooth_driving'), 'Smooth driving');
      expect(humanizeReportKey('speed'), 'Speed');
      expect(humanizeReportKey('Brake a bit earlier'), 'Brake a bit earlier');
      expect(humanizeReportKey('  '), '');
      expect(humanizeReportKey(''), '');
    });

    test('the trend line is warm in both directions', () {
      DriveReport withTrend(double d) => DriveReport(ready: true, rideId: 'r', trendDelta: d);
      expect(driveTrendLine(withTrend(4)), '4 points above your 30-day average');
      expect(driveTrendLine(withTrend(1)), '1 point above your 30-day average');
      expect(driveTrendLine(withTrend(0)), 'Right on your 30-day average');
      expect(driveTrendLine(withTrend(0.2)), 'Right on your 30-day average');
      final down = driveTrendLine(withTrend(-3))!;
      expect(down, '3 points to go to match your 30-day average');
      for (final bad in ['below', 'worse', 'dropped', 'decline', 'down']) {
        expect(down.toLowerCase(), isNot(contains(bad)));
      }
      expect(
        driveTrendLine(DriveReport(ready: true, rideId: 'r', trendText: 'Steady')),
        'Steady',
      );
      expect(driveTrendLine(DriveReport(ready: true, rideId: 'r')), isNull);
    });
  });

  group('stat formatting', () {
    test('distance', () {
      expect(formatReportDistance(12.44), '12.4 km');
      expect(formatReportDistance(0), '0.0 km');
      expect(formatReportDistance(150.2), '150 km');
      expect(formatReportDistance(null), '—');
    });

    test('duration', () {
      expect(formatReportDuration(33), '33 min');
      expect(formatReportDuration(59.6), '1 h');
      expect(formatReportDuration(60), '1 h');
      expect(formatReportDuration(65), '1 h 05 min');
      expect(formatReportDuration(125), '2 h 05 min');
      expect(formatReportDuration(null), '—');
    });

    test('money is CAD with two decimals', () {
      expect(formatReportMoney(18.5), '\$18.50');
      expect(formatReportMoney(0), '\$0.00');
      expect(formatReportMoney(null), '—');
    });
  });

  group('interpretDriveReportResponse', () {
    DriveReportFetch interpret(int status, String body) =>
        interpretDriveReportResponse(http.Response(body, status));

    test('200 with a report', () {
      final r = interpret(200, jsonEncode(fullJson));
      expect(r, isA<DriveReportFetched>());
      expect((r as DriveReportFetched).report.safetyScore, 87);
    });

    test('200 that says not ready is still a report to wait on', () {
      final r = interpret(200, jsonEncode({'ready': false, 'retry_after_s': 15}));
      expect((r as DriveReportFetched).report.ready, isFalse);
    });

    test('403 and 404 mean there is no report for this ride', () {
      expect(interpret(404, '{"detail":"nope"}'), isA<DriveReportMissing>());
      expect(interpret(403, ''), isA<DriveReportMissing>());
    });

    test('everything else is worth retrying', () {
      for (final status in [400, 401, 408, 429, 500, 502, 503]) {
        expect(interpret(status, ''), isA<DriveReportFetchFailed>(), reason: '$status');
      }
    });

    test('an unreadable 200 is a failure, not a crash', () {
      expect(interpret(200, 'not json'), isA<DriveReportFetchFailed>());
      expect(interpret(200, '[]'), isA<DriveReportFetchFailed>());
      expect(interpret(200, ''), isA<DriveReportFetchFailed>());
    });
  });

  group('polling', () {
    test('a report that is ready straight away needs no waiting', () async {
      final h = PollHarness([readyReport()]);
      final outcome = await h.service.poll('r1').result;
      expect(outcome, isA<DriveReportReady>());
      expect(h.fetcher.calls, 1);
      expect(h.timers.all, isEmpty);
    });

    test('waits for retry_after_s, then asks again', () async {
      final h = PollHarness([notReady(retryAfter: 25), readyReport()]);
      final poll = h.service.poll('r1');
      await h.settle();

      expect(h.timers.active.single.delay, const Duration(seconds: 25));
      expect(h.fetcher.calls, 1);
      await h.fireWait();

      final outcome = await poll.result;
      expect(outcome, isA<DriveReportReady>());
      expect(h.fetcher.calls, 2);
    });

    test('with no retry hint it waits the default 20 s', () async {
      final h = PollHarness([notReady(), readyReport()]);
      h.service.poll('r1');
      await h.settle();
      expect(h.timers.active.single.delay, const Duration(seconds: 20));
    });

    test('the server\'s hint is kept within 5..60 s', () async {
      final fast = PollHarness([notReady(retryAfter: 1), readyReport()]);
      fast.service.poll('r1');
      await fast.settle();
      expect(fast.timers.active.single.delay, const Duration(seconds: 5));

      final slow = PollHarness([notReady(retryAfter: 900), readyReport()]);
      slow.service.poll('r1');
      await slow.settle();
      expect(slow.timers.active.single.delay, const Duration(seconds: 60));

      final zero = PollHarness([notReady(retryAfter: 0), readyReport()]);
      zero.service.poll('r1');
      await zero.settle();
      expect(zero.timers.active.single.delay, const Duration(seconds: 5));
    });

    test('keeps asking past the server\'s 5-minute partial-report mark, and stops at about 7 minutes', () async {
      final h = PollHarness([notReady(retryAfter: 60)]); // never ready
      final poll = h.service.poll('r1');
      await h.settle();
      while (!poll.isFinished) {
        if (h.timers.active.isEmpty) break;
        await h.fireWait();
      }
      final outcome = await poll.result;

      expect(outcome, isA<DriveReportNotReady>());
      // t = 0, 60, 120, 180, 240, 300, 360, 420: the 300 s mark is NOT where it
      // gives up (that is when the server finalises a partial report).
      expect(h.fetcher.calls, 8);
      final elapsed = h.clock.now.difference(DateTime.utc(2026, 10, 1, 12));
      expect(elapsed, greaterThan(const Duration(minutes: 5)));
      expect(elapsed, lessThanOrEqualTo(const Duration(minutes: 7)));
      expect(h.timers.active, isEmpty);
    });

    test('the cap is configurable', () async {
      final h = PollHarness([notReady(retryAfter: 30)], maxWait: const Duration(seconds: 70));
      final poll = h.service.poll('r1');
      await h.settle();
      while (!poll.isFinished && h.timers.active.isNotEmpty) {
        await h.fireWait();
      }
      expect(await poll.result, isA<DriveReportNotReady>());
      expect(h.fetcher.calls, 3); // t=0, 30, 60
    });

    test('the server saying unavailable:true ends it at once (it will never come)', () async {
      final h = PollHarness([
        const DriveReportFetched(DriveReport(ready: false, rideId: 'r1', retryAfterS: 20, unavailable: true)),
        readyReport(),
      ]);
      final outcome = await h.service.poll('r1').result;
      expect(outcome, isA<DriveReportUnavailable>());
      expect(h.fetcher.calls, 1);
      expect(h.timers.all, isEmpty, reason: 'no wait scheduled');
    });

    test('no report for this ride (403/404) ends it at once', () async {
      for (final missing in [const DriveReportMissing()]) {
        final h = PollHarness([missing, readyReport()]);
        final outcome = await h.service.poll('r1').result;
        expect(outcome, isA<DriveReportUnavailable>());
        expect(h.fetcher.calls, 1);
        expect(h.timers.all, isEmpty);
      }
    });

    test('a failed request is retried after the default wait', () async {
      final h = PollHarness([const DriveReportFetchFailed(), readyReport()]);
      final poll = h.service.poll('r1');
      await h.settle();
      expect(h.timers.active.single.delay, const Duration(seconds: 20));
      await h.fireWait();
      expect(await poll.result, isA<DriveReportReady>());
    });

    test('a thrown error counts as a failed request', () async {
      final h = PollHarness([StateError('boom'), readyReport()]);
      final poll = h.service.poll('r1');
      await h.settle();
      await h.fireWait();
      expect(await poll.result, isA<DriveReportReady>());
    });

    test('six failures in a row end it quietly', () async {
      final h = PollHarness([const DriveReportFetchFailed()]); // forever
      final poll = h.service.poll('r1');
      await h.settle();
      while (!poll.isFinished && h.timers.active.isNotEmpty) {
        await h.fireWait();
      }
      expect(await poll.result, isA<DriveReportNotReady>());
      expect(h.fetcher.calls, 6);
    });

    test('a good answer resets the failure count', () async {
      final h = PollHarness([
        for (var i = 0; i < 5; i++) const DriveReportFetchFailed(),
        notReady(retryAfter: 10),
        for (var i = 0; i < 5; i++) const DriveReportFetchFailed(),
        readyReport(),
      ]);
      final poll = h.service.poll('r1');
      await h.settle();
      for (var i = 0; i < 11; i++) {
        await h.fireWait();
      }
      expect(await poll.result, isA<DriveReportReady>());
    });
  });

  group('cancelling (the driver left)', () {
    test('cancel stops a pending wait and never asks again', () async {
      final h = PollHarness([notReady(retryAfter: 30), readyReport()]);
      final poll = h.service.poll('r1');
      await h.settle();
      final waiting = h.timers.active.single;

      poll.cancel();
      expect(waiting.cancelled, isTrue);
      expect(await poll.result, isA<DriveReportCancelled>());
      expect(poll.isCancelled, isTrue);

      // Even if the platform fires the timer anyway:
      waiting.cancelled = false;
      waiting.fire();
      await h.settle();
      expect(h.fetcher.calls, 1);
    });

    test('cancelling while a request is in flight ignores its answer', () async {
      final gate = Completer<DriveReportFetch>();
      final calls = <String>[];
      final timers = FakeTimers();
      final service = DriveReportService.custom(
        fetch: (id) {
          calls.add(id);
          return gate.future;
        },
        timer: timers.create,
      );
      final poll = service.poll('r1');
      await pumpEventQueue();
      poll.cancel();
      gate.complete(DriveReportFetched(readyReport()));
      await pumpEventQueue();

      expect(await poll.result, isA<DriveReportCancelled>());
      expect(service.cached('r1'), isNull, reason: 'a cancelled poll must not cache');
      expect(timers.all, isEmpty);
    });

    test('cancelling after it finished changes nothing', () async {
      final h = PollHarness([readyReport()]);
      final poll = h.service.poll('r1');
      expect(await poll.result, isA<DriveReportReady>());
      poll.cancel();
      expect(await poll.result, isA<DriveReportReady>());
    });

    test('cancel is idempotent', () async {
      final h = PollHarness([notReady()]);
      final poll = h.service.poll('r1');
      await h.settle();
      poll.cancel();
      poll.cancel();
      expect(await poll.result, isA<DriveReportCancelled>());
    });
  });

  group('the service', () {
    test('a ready report is cached and later polls answer from it', () async {
      final h = PollHarness([readyReport(score: 91)]);
      await h.service.poll('r1').result;
      expect(h.service.cached('r1')!.safetyScore, 91);

      final again = await h.service.poll('r1').result;
      expect((again as DriveReportReady).report.safetyScore, 91);
      expect(h.fetcher.calls, 1, reason: 'no second request');
    });

    test('reports for different rides are kept apart', () async {
      final h = PollHarness([readyReport(rideId: 'a', score: 70), readyReport(rideId: 'b', score: 95)]);
      await h.service.poll('a').result;
      await h.service.poll('b').result;
      expect(h.service.cached('a')!.safetyScore, 70);
      expect(h.service.cached('b')!.safetyScore, 95);
      expect(h.fetcher.rides, ['a', 'b']);
      expect(h.service.cached('c'), isNull);
    });

    test('watch announces a report when it becomes ready', () async {
      final h = PollHarness([notReady(retryAfter: 10), readyReport(score: 82)]);
      final announced = <DriveReport>[];
      h.service.readyReports.listen(announced.add);

      h.service.watch('r1');
      await h.settle();
      expect(announced, isEmpty);
      await h.fireWait();
      await h.settle();

      expect(announced.single.safetyScore, 82);
    });

    test('watch stays silent when nothing ever becomes ready', () async {
      final h = PollHarness([notReady(retryAfter: 60)]);
      final announced = <DriveReport>[];
      h.service.readyReports.listen(announced.add);
      final poll = h.service.watch('r1');
      await h.settle();
      while (!poll.isFinished && h.timers.active.isNotEmpty) {
        await h.fireWait();
      }
      await h.settle();
      expect(announced, isEmpty);
    });

    test('there is one watch per ride', () async {
      final h = PollHarness([notReady(retryAfter: 30)]);
      final a = h.service.watch('r1');
      final b = h.service.watch('r1');
      await h.settle();
      expect(identical(a, b), isTrue);
      expect(h.fetcher.calls, 1);
      a.cancel();
    });

    test('watching an already-fetched report finishes at once, without announcing', () async {
      final h = PollHarness([readyReport(score: 90)]);
      await h.service.poll('r1').result;
      final announced = <DriveReport>[];
      h.service.readyReports.listen(announced.add);

      final watch = h.service.watch('r1');
      expect(await watch.result, isA<DriveReportReady>());
      await h.settle();
      expect(announced, isEmpty);
      expect(h.fetcher.calls, 1);
    });

    test('a screen\'s poll does NOT kill the background watch', () async {
      final h = PollHarness([notReady(retryAfter: 30)]);
      final watch = h.service.watch('r1');
      await h.settle();
      final poll = h.service.poll('r1');
      await h.settle();
      expect(watch.isCancelled, isFalse);
      expect(poll.isCancelled, isFalse);
      poll.cancel();
      expect(watch.isCancelled, isFalse, reason: 'leaving the screen keeps the watch alive');
      watch.cancel();
    });

    test('driver leaves the screen before the report lands: the "ready" banner still comes', () async {
      final h = PollHarness([notReady(retryAfter: 30), readyReport(score: 88)]);
      final announced = <DriveReport>[];
      h.service.readyReports.listen(announced.add);
      h.service.watch('r1');
      await h.settle();
      final screen = h.service.poll('r1');
      await h.settle();

      screen.cancel(); // they left the report screen
      await h.settle();
      while (h.timers.active.isNotEmpty) {
        await h.fireWait();
      }
      await h.settle();

      expect(announced.map((r) => r.safetyScore), [88]);
    });

    test('no banner for a report the driver is already looking at', () async {
      final h = PollHarness([notReady(retryAfter: 30), readyReport(score: 88)]);
      final announced = <DriveReport>[];
      h.service.readyReports.listen(announced.add);
      h.service.watch('r1');
      await h.settle();
      final screen = h.service.poll('r1');
      await h.settle();
      while (!screen.isFinished && h.timers.active.isNotEmpty) {
        await h.fireWait();
      }
      expect(await screen.result, isA<DriveReportReady>());
      await h.settle();
      expect(announced, isEmpty);
    });

    test('cancelAll stops every background watch', () async {
      final h = PollHarness([notReady(retryAfter: 30)]);
      final a = h.service.watch('a');
      final b = h.service.watch('b');
      await h.settle();
      h.service.cancelAll();
      expect(a.isCancelled, isTrue);
      expect(b.isCancelled, isTrue);
      expect(h.timers.active, isEmpty);
    });

    test('clear (logout) also forgets cached reports', () async {
      final h = PollHarness([readyReport()]);
      await h.service.poll('r1').result;
      expect(h.service.cached('r1'), isNotNull);
      h.service.clear();
      expect(h.service.cached('r1'), isNull);
    });
  });
}
