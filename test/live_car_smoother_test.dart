// LiveCarSmoother (2026-12-16): how the driver's car is drawn from live GPS.
// See test/live_car_smoothness_test.dart for the realistic-feed comparison.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/live_car_smoother.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/tracking_service.dart';

const _o = LatLng(49.8875, -97.1600);
const _mPerDeg = 111320.0;
final _cos = math.cos(_o.latitude * math.pi / 180);

/// [x] metres east, [y] metres north of [_o].
LatLng _p(double x, double y) =>
    LatLng(_o.latitude + y / _mPerDeg, _o.longitude + x / (_mPerDeg * _cos));
double _x(LatLng p) => (p.longitude - _o.longitude) * _mPerDeg * _cos;
double _y(LatLng p) => (p.latitude - _o.latitude) * _mPerDeg;

/// Fixes at 1 s driving east at [v] m/s, from t = 0 to [until].
LiveCarSmoother _eastbound({double v = 10, int until = 5}) {
  final s = LiveCarSmoother();
  for (var t = 0; t <= until; t++) {
    s.addFix(_p(v * t, 0), t.toDouble(),
        accuracyM: 5, speedMps: v, course: 90);
  }
  return s;
}

void main() {
  test('between fixes the car keeps moving, level with the driver', () {
    final s = _eastbound(until: 10);
    final a = s.sample(10.25), b = s.sample(10.5), c = s.sample(10.75);
    expect(_x(a.position), lessThan(_x(b.position)));
    expect(_x(b.position), lessThan(_x(c.position)));
    // The driver is at 105 m at 10.5 s: the car is not a fix behind.
    expect(_x(b.position), closeTo(105, 3));
    expect(b.speed, closeTo(10, 1));
    expect(b.heading!, closeTo(90, 2));
  });

  test('a noisy fix moves the car on smoothly, never in a jump', () {
    final s = _eastbound();
    final before = s.sample(5.999);
    // 4 m north of the line and 3 m ahead: plain GPS noise.
    s.addFix(_p(63, 4), 6, accuracyM: 6, speedMps: 10, course: 90);
    final after = s.sample(6.001);
    final dx = _x(after.position) - _x(before.position);
    final dy = _y(after.position) - _y(before.position);
    expect(math.sqrt(dx * dx + dy * dy), lessThan(0.1),
        reason: 'position is continuous across the fix');
    expect((after.speed - before.speed).abs(), lessThan(0.3),
        reason: 'and so is speed');
    // It drifts toward the fix over the next second, without turning to it.
    double? maxTurn;
    for (var t = 6.0; t < 7.0; t += 0.05) {
      final d = (s.sample(t).heading! - 90).abs();
      maxTurn = math.max(maxTurn ?? 0, d);
    }
    expect(maxTurn, lessThan(6));
  });

  test('a parked car stays put while GPS wanders, and keeps facing', () {
    final s = _eastbound(v: 5, until: 3);
    // Stopped at x≈15: speed 0, course 0 (Android) and wander of a few m.
    final rnd = math.Random(3);
    for (var t = 4; t < 30; t++) {
      s.addFix(
        _p(15 + 8 * (rnd.nextDouble() - .5), 8 * (rnd.nextDouble() - .5)),
        t.toDouble(),
        accuracyM: 6,
        speedMps: 0,
        course: 0,
      );
    }
    final a = s.sample(10), b = s.sample(29.5);
    expect(_x(a.position), closeTo(_x(b.position), 0.05));
    expect(_y(a.position), closeTo(_y(b.position), 0.05));
    expect(b.heading!, closeTo(90, 1), reason: 'no spin to the stopped course');
    expect(s.settledAt(29.5), isTrue);
  });

  test('pulling away from parked moves at once', () {
    final s = LiveCarSmoother();
    for (var t = 0; t < 5; t++) {
      s.addFix(_p(0, 0), t.toDouble(), accuracyM: 5, speedMps: 0, course: -1);
    }
    s.addFix(_p(0, 3), 5, accuracyM: 5, speedMps: 3, course: 0);
    s.addFix(_p(0, 9), 6, accuracyM: 5, speedMps: 6, course: 0);
    expect(_y(s.sample(6.5).position), greaterThan(5));
    expect(s.sample(6.5).heading!, closeTo(0, 3));
  });

  test('a fix that does not come: the car rolls on a little, then stops', () {
    final s = _eastbound(); // last fix at 50 m, t = 5
    final rolling = s.sample(6.4);
    expect(rolling.speed, greaterThan(5), reason: 'still dead-reckoning');
    final end = s.sample(20);
    expect(end.speed, 0);
    // 10 m/s for 2.5 intervals (one skipped fix must not show), then a
    // 1.5 s slow-down: about 32 m past the last fix.
    expect(_x(end.position), greaterThan(75));
    expect(_x(end.position), lessThan(90), reason: 'not off down the road');
    expect(s.settledAt(20), isTrue);
  });

  test('a jump over 80 m is a relocation: placed, not glided', () {
    final s = _eastbound();
    expect(
      s.addFix(_p(300, 0), 6, accuracyM: 5, speedMps: 10, course: 90),
      isFalse,
    );
    expect(_x(s.sample(6).position), closeTo(300, 0.01));
    // Out of the tunnel at 10 m/s: it carries on from there at that speed.
    expect(s.sample(6.5).speed, closeTo(10, 0.01));
    expect(_x(s.sample(6.5).position), closeTo(305, 0.1));
  });

  test('a poor fix pulls less than an accurate one', () {
    double pulled(double acc) {
      final s = LiveCarSmoother();
      for (var t = 0; t <= 3; t++) {
        s.addFix(_p(10.0 * t, 0), t.toDouble(),
            accuracyM: 5, speedMps: 10, course: 90);
      }
      s.addFix(_p(40, 10), 4, accuracyM: acc, speedMps: 10, course: 90);
      return _y(s.sample(6).position);
    }

    expect(pulled(30), lessThan(pulled(4)));
    expect(pulled(4), greaterThan(0));
  });

  test("a stopped phone's course is not the car's heading", () {
    // Android reports course 0 (north) when stopped.
    expect(TrackingService.courseIsReal(heading: 0, speedMps: 0), isFalse);
    expect(TrackingService.courseIsReal(heading: 200, speedMps: 1), isFalse);
    expect(TrackingService.courseIsReal(heading: 90, speedMps: 8), isTrue);
    // Speed unknown (iOS -1): a valid course is trusted.
    expect(TrackingService.courseIsReal(heading: 45, speedMps: -1), isTrue);
    expect(TrackingService.courseIsReal(heading: -1, speedMps: 8), isFalse);
  });

  test('a phone that reports speed 0 while driving still moves', () {
    // No speed reading: Android gives 0, the iOS simulator too.
    final s = LiveCarSmoother();
    for (var t = 0; t <= 15; t++) {
      s.addFix(_p(10.0 * t, 0), t.toDouble(),
          accuracyM: 5, speedMps: 0, course: -1);
    }
    final a = s.sample(15.3), b = s.sample(15.6);
    expect(_x(b.position) - _x(a.position), greaterThan(2),
        reason: 'not held as parked');
    expect(b.speed, closeTo(10, 2.5));
    expect(b.heading!, closeTo(90, 5));
  });
}
