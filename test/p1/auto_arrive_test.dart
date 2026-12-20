// Phase 1 item 3: auto-arrive. Within 40 m of the pickup, GPS accuracy at
// most 12 m, and the mean of the last three speed readings at most 8 km/h,
// the app calls POST .../arrived {"source":"auto", ...}. Bad GPS never arrives.
// 409 AUTO_ARRIVE_DISABLED stops silently; AUTO_ARRIVE_REJECTED keeps watching;
// an older API means manual only.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/gps_fix.dart';
import 'package:riden_driver_app/services/auto_arrive.dart';

import '../support/fake_timers.dart';

// ~0.0003 degrees of latitude is ~33 m; 0.0001 is ~11 m.
const _pickupLat = 49.2800;
const _pickupLng = -123.1200;

GpsFix fix({
  double dLat = 0.0001, // ~11 m north of the pickup
  double acc = 6,
  double kmh = 2,
  DateTime? at,
}) => GpsFix(
  lat: _pickupLat + dLat,
  lng: _pickupLng,
  accuracyM: acc,
  speedMps: kmh / 3.6,
  at: at ?? DateTime.utc(2026),
);

void main() {
  group('AutoArriveGate', () {
    late AutoArriveGate gate;
    setUp(() => gate = AutoArriveGate());

    AutoArriveReading feed(GpsFix f, {double dist = 11}) =>
        gate.evaluate(f, distanceM: dist);

    test('three steady, accurate readings inside 40 m are ready', () {
      expect(feed(fix()).verdict, AutoArriveVerdict.settling);
      expect(feed(fix()).verdict, AutoArriveVerdict.settling);
      final r = feed(fix());
      expect(r.verdict, AutoArriveVerdict.ready);
      expect(r.speedKmh, closeTo(2, 0.01));
      expect(r.accuracyM, 6);
    });

    test('outside 40 m is far away and clears the window', () {
      feed(fix());
      feed(fix());
      expect(feed(fix(), dist: 41).verdict, AutoArriveVerdict.farAway);
      // The window restarted: two more readings are still only settling.
      feed(fix());
      expect(feed(fix()).verdict, AutoArriveVerdict.settling);
    });

    test('exactly 40 m is inside', () {
      for (var i = 0; i < 3; i++) {
        feed(fix(), dist: 40);
      }
      expect(feed(fix(), dist: 40).ready, isTrue);
    });

    test('accuracy worse than 12 m is bad GPS and clears the window', () {
      feed(fix());
      feed(fix());
      expect(feed(fix(acc: 12.5)).verdict, AutoArriveVerdict.badGps);
      expect(feed(fix()).verdict, AutoArriveVerdict.settling);
      expect(feed(fix()).verdict, AutoArriveVerdict.settling);
      expect(feed(fix()).ready, isTrue);
    });

    test('accuracy of exactly 12 m is good', () {
      for (var i = 0; i < 3; i++) {
        gate.evaluate(fix(acc: 12), distanceM: 5);
      }
      expect(gate.evaluate(fix(acc: 12), distanceM: 5).ready, isTrue);
    });

    test('unknown accuracy (0 or negative) is bad GPS', () {
      expect(feed(fix(acc: 0)).verdict, AutoArriveVerdict.badGps);
      expect(feed(fix(acc: -1)).verdict, AutoArriveVerdict.badGps);
      expect(feed(fix(acc: double.nan)).verdict, AutoArriveVerdict.badGps);
    });

    test('no speed reading is bad GPS', () {
      final noSpeed = GpsFix(
        lat: _pickupLat,
        lng: _pickupLng,
        accuracyM: 5,
        speedMps: -1,
        at: DateTime.utc(2026),
      );
      expect(feed(noSpeed).verdict, AutoArriveVerdict.badGps);
    });

    test('the speed is smoothed over three readings, not judged on one', () {
      feed(fix(kmh: 3));
      feed(fix(kmh: 3));
      // 3, 3, 14 -> mean 6.67: ready despite one fast reading.
      expect(feed(fix(kmh: 14)).ready, isTrue);
    });

    test('a mean above 8 km/h is still moving', () {
      feed(fix(kmh: 9));
      feed(fix(kmh: 9));
      final r = feed(fix(kmh: 9));
      expect(r.verdict, AutoArriveVerdict.tooFast);
      expect(r.speedKmh, closeTo(9, 0.01));
    });

    test('exactly a mean of 8 km/h passes', () {
      feed(fix(kmh: 8));
      feed(fix(kmh: 8));
      expect(feed(fix(kmh: 8)).ready, isTrue);
    });

    test('only the last three readings count (a slow start fades out)', () {
      for (var i = 0; i < 3; i++) {
        feed(fix(kmh: 30));
      }
      feed(fix(kmh: 1));
      feed(fix(kmh: 1));
      expect(feed(fix(kmh: 1)).ready, isTrue);
    });
  });

  group('classifyAutoArriveResponse', () {
    AutoArriveOutcome of(int status, [String body = '']) =>
        classifyAutoArriveResponse(status, body).outcome;

    test('2xx is arrived', () {
      expect(of(200), AutoArriveOutcome.arrived);
      expect(of(201, '{}'), AutoArriveOutcome.arrived);
    });

    test('409 AUTO_ARRIVE_DISABLED in a detail map', () {
      expect(
        of(409, '{"detail":{"code":"AUTO_ARRIVE_DISABLED","message":"off"}}'),
        AutoArriveOutcome.disabled,
      );
    });

    test('409 AUTO_ARRIVE_REJECTED carries its reason', () {
      final r = classifyAutoArriveResponse(
        409,
        '{"detail":{"code":"AUTO_ARRIVE_REJECTED","reason":"too_far"}}',
      );
      expect(r.outcome, AutoArriveOutcome.rejected);
      expect(r.reason, 'too_far');
    });

    test('a code written as plain text is still recognised', () {
      expect(
        of(409, '{"detail":"AUTO_ARRIVE_DISABLED"}'),
        AutoArriveOutcome.disabled,
      );
    });

    test('409 RIDE_STATE_CHANGED means the ride moved on', () {
      expect(
        of(409, '{"detail":{"code":"RIDE_STATE_CHANGED","message":"x"}}'),
        AutoArriveOutcome.stateChanged,
      );
    });

    test('an unknown 409 is a failure, not a verdict', () {
      expect(of(409, '{"detail":"Something else"}'), AutoArriveOutcome.failed);
    });

    test('an API that cannot take the body is unsupported', () {
      for (final s in [400, 404, 405, 415, 422]) {
        expect(of(s), AutoArriveOutcome.unsupported, reason: '$s');
      }
    });

    test('5xx and auth failures are failures', () {
      expect(of(500), AutoArriveOutcome.failed);
      expect(of(503), AutoArriveOutcome.failed);
      expect(of(401), AutoArriveOutcome.failed);
    });
  });

  group('AutoArriveController', () {
    late StreamController<GpsFix> fixes;
    late FakeClock clock;
    late List<(double, double)> calls;
    late AutoArriveResult Function() answer;
    late int arrived;
    late List<String?> rejects;
    late AutoArriveController c;

    setUp(() {
      AutoArriveController.unsupportedApi = false;
      fixes = StreamController<GpsFix>.broadcast(sync: true);
      clock = FakeClock();
      calls = [];
      arrived = 0;
      rejects = [];
      answer = () => const AutoArriveResult(AutoArriveOutcome.arrived);
      c = AutoArriveController(
        fixes: fixes.stream,
        pickup: () => [_pickupLat, _pickupLng],
        post: (acc, speed) async {
          calls.add((acc, speed));
          return answer();
        },
        onArrived: () => arrived++,
        onRejected: rejects.add,
        now: clock.call,
      )..start();
    });
    tearDown(() async {
      c.stop();
      await fixes.close();
      AutoArriveController.unsupportedApi = false;
    });

    Future<void> drive(int n, [GpsFix? f]) async {
      for (var i = 0; i < n; i++) {
        fixes.add(f ?? fix());
        await pumpEventQueue();
      }
    }

    test('posts once, with accuracy and the smoothed speed, then arrives',
        () async {
      await drive(2);
      expect(calls, isEmpty, reason: 'two readings are not enough');
      await drive(1);
      expect(calls, [(6.0, 2.0)]);
      expect(arrived, 1);
      expect(c.isFinished, isTrue);
      expect(c.isWatching, isFalse);
      await drive(5);
      expect(calls.length, 1, reason: 'never posts a second time');
    });

    test('never posts on bad GPS', () async {
      await drive(10, fix(acc: 40));
      await drive(10, fix(kmh: 30));
      await drive(10, fix(dLat: 0.002)); // ~220 m away
      expect(calls, isEmpty);
      expect(arrived, 0);
    });

    test('409 AUTO_ARRIVE_DISABLED stops quietly: no more tries, manual stays',
        () async {
      answer = () => const AutoArriveResult(AutoArriveOutcome.disabled);
      await drive(3);
      expect(calls.length, 1);
      expect(arrived, 0);
      expect(rejects, isEmpty, reason: 'silent');
      expect(c.isFinished, isTrue);
      await drive(10);
      expect(calls.length, 1);
    });

    test('409 AUTO_ARRIVE_REJECTED keeps watching, after a pause', () async {
      answer = () => const AutoArriveResult(
        AutoArriveOutcome.rejected,
        reason: 'too_far',
      );
      await drive(3);
      expect(calls.length, 1);
      expect(rejects, ['too_far']);
      expect(c.isFinished, isFalse);
      expect(c.isWatching, isTrue);

      // Inside the pause nothing is posted, however steady the GPS.
      await drive(6);
      expect(calls.length, 1);

      clock.advance(const Duration(seconds: 11));
      answer = () => const AutoArriveResult(AutoArriveOutcome.arrived);
      await drive(3);
      expect(calls.length, 2);
      expect(arrived, 1);
    });

    test('an API without body support: manual only, now and for later rides',
        () async {
      answer = () => const AutoArriveResult(AutoArriveOutcome.unsupported);
      await drive(3);
      expect(c.isFinished, isTrue);
      expect(AutoArriveController.unsupportedApi, isTrue);

      final next = AutoArriveController(
        fixes: fixes.stream,
        pickup: () => [_pickupLat, _pickupLng],
        post: (a, s) async {
          calls.add((a, s));
          return answer();
        },
      )..start();
      expect(next.isFinished, isTrue);
      expect(next.isWatching, isFalse);
      await drive(5);
      expect(calls.length, 1);
    });

    test('a failed call pauses, then gives up for the ride after three',
        () async {
      answer = () => const AutoArriveResult(AutoArriveOutcome.failed);
      await drive(3);
      expect(calls.length, 1);
      clock.advance(const Duration(seconds: 16));
      await drive(3);
      expect(calls.length, 2);
      clock.advance(const Duration(seconds: 16));
      await drive(3);
      expect(calls.length, 3);
      expect(c.isFinished, isTrue, reason: 'manual Arrive is still there');
      clock.advance(const Duration(seconds: 16));
      await drive(5);
      expect(calls.length, 3);
    });

    test('the ride moving on (state changed) stops it', () async {
      answer = () => const AutoArriveResult(AutoArriveOutcome.stateChanged);
      await drive(3);
      expect(c.isFinished, isTrue);
      expect(arrived, 0);
    });

    test('a throwing post counts as a failure, not a crash', () async {
      c.stop();
      final boom = AutoArriveController(
        fixes: fixes.stream,
        pickup: () => [_pickupLat, _pickupLng],
        post: (a, s) async => throw Exception('socket'),
        now: clock.call,
      )..start();
      await drive(3);
      expect(boom.isFinished, isFalse);
      boom.stop();
    });

    test('disable() (the driver said the location is wrong) ends it', () async {
      c.disable();
      await drive(5);
      expect(calls, isEmpty);
      expect(c.isFinished, isTrue);
    });

    test('an unset pickup (0, 0) never posts', () async {
      c.stop();
      final none = AutoArriveController(
        fixes: fixes.stream,
        pickup: () => [0, 0],
        post: (a, s) async {
          calls.add((a, s));
          return answer();
        },
      )..start();
      await drive(5);
      expect(calls, isEmpty);
      none.stop();
    });
  });
}
