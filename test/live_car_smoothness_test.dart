// Driver car icon "not stable and doesn't go smooth" on a real phone
// (2026-12-16). The simulator's GPS is clean; a phone's is not. This drives
// the old live glide (a new straight line to fix + speed x interval along the
// raw course at every fix) and LiveCarSmoother with the same realistic feed —
// correlated position noise, Doppler speed, noisy course at crawl, Android's
// course 0 when stopped, uneven and missed fixes — and measures the car as
// drawn at 60 fps.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/map/live_car_smoother.dart';
import 'package:riden_driver_app/map/map_types.dart';

const _fps = 60.0;
const _debug = false;
const _origin = LatLng(49.8875, -97.1600);
const _mPerDeg = 111320.0;
final _cosLat = math.cos(_origin.latitude * math.pi / 180);

LatLng _ll(double x, double y) => LatLng(
  _origin.latitude + y / _mPerDeg,
  _origin.longitude + x / (_mPerDeg * _cosLat),
);
(double, double) _xy(LatLng p) => (
  (p.longitude - _origin.longitude) * _mPerDeg * _cosLat,
  (p.latitude - _origin.latitude) * _mPerDeg,
);

class _Truth {
  _Truth(this.t, this.x, this.y, this.speed, this.heading);
  final double t, x, y, speed, heading;
}

/// A city drive: pull away east, cruise, a 90° left turn, cruise north,
/// stop at a light for 12 s, pull away again.
List<_Truth> _drive() {
  // (until, accel m/s², yaw °/s)
  const plan = <(double, double, double)>[
    (6, 2, 0),
    (16, 0, 0),
    (18, -2, 0),
    (21.93, 0, -22.9), // 8 m/s, radius 20 m
    (24, 2, 0),
    (34, 0, 0),
    (41, -2, 0), // clamps at 0 just past 40 s
    (53, 0, 0),
    (59, 2, 0),
    (65, 0, 0),
  ];
  const dt = 1 / 240;
  var t = 0.0, x = 0.0, y = 0.0, v = 0.0, h = 90.0;
  final out = <_Truth>[_Truth(0, 0, 0, 0, 90)];
  var i = 0;
  while (i < plan.length) {
    final (until, a, yaw) = plan[i];
    if (t >= until) {
      i++;
      continue;
    }
    v = (v + a * dt).clamp(0.0, 40.0);
    if (v > 0.5) h = (h + yaw * dt + 360) % 360;
    final r = h * math.pi / 180;
    x += v * math.sin(r) * dt;
    y += v * math.cos(r) * dt;
    t += dt;
    out.add(_Truth(t, x, y, v, h));
  }
  return out;
}

_Truth _at(List<_Truth> path, double t) {
  final i = (t * 240).round().clamp(0, path.length - 1);
  return path[i];
}

class _Fix {
  _Fix(this.t, this.x, this.y, this.acc, this.speed, this.course);
  final double t, x, y, acc, speed, course;
}

/// What a phone reports while driving [path]. [noSpeed]: a phone (or the
/// simulator) that has no speed reading and reports speed 0, course -1.
List<_Fix> _gps(List<_Truth> path, int seed, {bool noSpeed = false}) {
  final rnd = math.Random(seed);
  double g() {
    // Box-Muller.
    final u = 1 - rnd.nextDouble(), w = rnd.nextDouble();
    return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * w);
  }

  final fixes = <_Fix>[];
  var ex = 0.0, ey = 0.0;
  const sigma = 4.0, rho = 0.75; // correlated wander, per second
  final end = path.last.t;
  var t = 0.5;
  while (t < end) {
    final tr = _at(path, t);
    ex = rho * ex + math.sqrt(1 - rho * rho) * sigma * g();
    ey = rho * ey + math.sqrt(1 - rho * rho) * sigma * g();
    final stopped = tr.speed < 0.3;
    final speed = stopped ? 0.0 : math.max(0.0, tr.speed + 0.35 * g());
    final courseSd = tr.speed > 3 ? 4.0 : 25.0;
    final course = stopped ? 0.0 : (tr.heading + courseSd * g() + 360) % 360;
    fixes.add(
      _Fix(
        t,
        tr.x + ex,
        tr.y + ey,
        5 + 3 * rnd.nextDouble(),
        noSpeed ? 0 : speed,
        noSpeed ? -1 : course,
      ),
    );
    // About one a second, uneven; now and then one goes missing.
    t += rnd.nextDouble() < 0.08 ? 2.0 + 0.5 * rnd.nextDouble() : 0.85 + 0.3 * rnd.nextDouble();
  }
  return fixes;
}

abstract class _Drawer {
  void fix(_Fix f);
  (double, double, double) draw(double t); // x, y, target heading
}

/// The glide as it was: map_cache_service glideCarToExactLocation + ticker.
class _OldGlide implements _Drawer {
  double? cx, cy; // drawn
  double? fromX, fromY, toX, toY;
  double lineStart = 0, lineSecs = 1, lineSpeed = 0;
  double? prevT, prevX, prevY;
  double targetHeading = 0;

  @override
  void fix(_Fix f) {
    final interval = prevT == null ? 1.0 : (f.t - prevT!).clamp(0.3, 3.0);
    final px = prevX, py = prevY;
    prevT = f.t;
    prevX = f.x;
    prevY = f.y;
    if (cx == null || math.sqrt(math.pow(f.x - cx!, 2) + math.pow(f.y - cy!, 2)) > 80) {
      cx = f.x;
      cy = f.y;
      fromX = null;
      targetHeading = f.course;
      return;
    }
    var v = f.speed >= 0
        ? f.speed
        : (px == null ? 0.0 : math.sqrt(math.pow(f.x - px, 2) + math.pow(f.y - py!, 2)) / interval);
    v = math.min(v, 40);
    var ax = f.x, ay = f.y;
    if (v >= 1 && f.course >= 0) {
      final lead = math.min(v * interval, 40.0);
      final r = f.course * math.pi / 180;
      ax += lead * math.sin(r);
      ay += lead * math.cos(r);
    }
    final toAim = math.sqrt(math.pow(ax - cx!, 2) + math.pow(ay - cy!, 2));
    if (v < 1 && toAim < 3) {
      targetHeading = f.course;
      return;
    }
    targetHeading = f.course;
    fromX = cx;
    fromY = cy;
    toX = ax;
    toY = ay;
    lineStart = f.t;
    lineSecs = interval.toDouble();
    lineSpeed = toAim / interval;
  }

  @override
  (double, double, double) draw(double t) {
    if (fromX != null) {
      final el = t - lineStart;
      final u = (el / lineSecs).clamp(0.0, 1.0);
      final coast = lineSpeed >= 1 ? math.min(lineSecs * 0.6, 1.0) : 0.0;
      final over = el - lineSecs;
      if (u < 1) {
        cx = fromX! + (toX! - fromX!) * u;
        cy = fromY! + (toY! - fromY!) * u;
      } else {
        var m = 0.0;
        if (lineSpeed > 0 && over > 0 && coast > 0) {
          final tt = math.min(over, coast);
          m = lineSpeed * (tt - tt * tt / (2 * coast));
        }
        final d = math.sqrt(math.pow(toX! - fromX!, 2) + math.pow(toY! - fromY!, 2));
        final ux = d > 0 ? (toX! - fromX!) / d : 0.0, uy = d > 0 ? (toY! - fromY!) / d : 0.0;
        cx = toX! + ux * m;
        cy = toY! + uy * m;
      }
    }
    return (cx ?? 0, cy ?? 0, targetHeading);
  }
}

class _NewGlide implements _Drawer {
  final s = LiveCarSmoother();
  double heading = 90;

  @override
  void fix(_Fix f) => s.addFix(
    _ll(f.x, f.y),
    f.t,
    accuracyM: f.acc,
    speedMps: f.speed,
    course: f.course,
  );

  @override
  (double, double, double) draw(double t) {
    final o = s.sample(t);
    final (x, y) = _xy(o.position);
    if (o.heading != null) heading = o.heading!;
    return (x, y, heading);
  }
}

class _Score {
  double accelRms = 0, spikes = 0, crossTrack = 0, lag = 0;
  double headingExcess = 0, parkedMove = 0, backward = 0;

  @override
  String toString() =>
      'accel RMS ${accelRms.toStringAsFixed(2)} m/s², '
      'jolts ${spikes.toStringAsFixed(1)}, '
      'off-line ${crossTrack.toStringAsFixed(2)} m, '
      'behind ${lag.toStringAsFixed(2)} m, '
      'extra turning ${headingExcess.toStringAsFixed(0)}°, '
      'parked drift ${parkedMove.toStringAsFixed(2)} m, '
      'backwards ${backward.toStringAsFixed(2)} m';
}

double _angleDiff(double from, double to) => ((to - from + 540) % 360) - 180;

_Score _run(_Drawer Function() make, int seed, {bool noSpeed = false}) {
  final path = _drive();
  final fixes = _gps(path, seed, noSpeed: noSpeed);
  final d = make();
  final sc = _Score();
  var fi = 0;
  const dt = 1 / _fps;
  // The app eases the drawn heading toward the target (0.3 per 50 ms, at
  // most 12° per 50 ms) — the same for both.
  final share = 1 - math.pow(1 - 0.3, dt / 0.05);
  final maxTurn = 12 * dt / 0.05;
  double? hd, px, py, pvx, pvy;
  var truthTurn = 0.0, drawnTurn = 0.0;
  double? prevTruthH;
  var n = 0, accSq = 0.0;
  final endT = path.last.t;
  for (var t = 1.0; t < endT; t += dt) {
    while (fi < fixes.length && fixes[fi].t <= t) {
      d.fix(fixes[fi++]);
    }
    final (x, y, target) = d.draw(t);
    final step = (_angleDiff(hd ?? target, target) * share).clamp(-maxTurn, maxTurn);
    final newHd = ((hd ?? target) + step + 360) % 360;
    if (hd != null) drawnTurn += _angleDiff(hd, newHd).abs();
    hd = newHd;
    final tr = _at(path, t);
    if (prevTruthH != null) truthTurn += _angleDiff(prevTruthH, tr.heading).abs();
    prevTruthH = tr.heading;
    if (px != null) {
      final vx = (x - px) / dt, vy = (y - py!) / dt;
      if (pvx != null) {
        final ax = (vx - pvx) / dt, ay = (vy - pvy!) / dt;
        final a = math.sqrt(ax * ax + ay * ay);
        accSq += a * a;
        n++;
        // A lurch: the speed jumps by over 0.5 m/s between two frames.
        if (a > 30) sc.spikes++;
        if (_debug && d is _NewGlide && a > 30) {
          // ignore: avoid_print
          print('jolt seed $seed t=${t.toStringAsFixed(2)} a=${a.toStringAsFixed(0)} truthV=${tr.speed.toStringAsFixed(1)}');
        }
      }
      pvx = vx;
      pvy = vy;
      final moved = math.sqrt((x - px) * (x - px) + (y - py) * (y - py));
      // Truth stopped (and settled for 2 s): any movement is drift.
      if (tr.speed < 0.01 && _at(path, t - 2).speed < 0.01) {
        sc.parkedMove += moved;
        if (_debug && d is _NewGlide && moved > 0.001) {
          // ignore: avoid_print
          print('seed $seed t=${t.toStringAsFixed(2)} moved ${moved.toStringAsFixed(3)}');
        }
      }
      if (tr.speed > 1) {
        final r = tr.heading * math.pi / 180;
        final along = (x - px) * math.sin(r) + (y - py) * math.cos(r);
        if (along < 0) sc.backward += -along;
      }
    }
    px = x;
    py = y;
    // Off the driven line (nearest truth point within ±10 s) and behind it.
    var best = double.infinity;
    for (var k = -2400; k <= 2400; k += 6) {
      final i = (t * 240).round() + k;
      if (i < 0 || i >= path.length) continue;
      final q = path[i];
      final dd = (q.x - x) * (q.x - x) + (q.y - y) * (q.y - y);
      if (dd < best) best = dd;
    }
    sc.crossTrack += math.sqrt(best);
    sc.lag += math.sqrt((tr.x - x) * (tr.x - x) + (tr.y - y) * (tr.y - y));
  }
  final frames = (endT - 1) * _fps;
  sc.accelRms = math.sqrt(accSq / math.max(1, n));
  sc.crossTrack /= frames;
  sc.lag /= frames;
  sc.headingExcess = drawnTurn - truthTurn;
  return sc;
}

_Score _mean(List<_Score> s) {
  final m = _Score();
  for (final x in s) {
    m.accelRms += x.accelRms / s.length;
    m.spikes += x.spikes / s.length;
    m.crossTrack += x.crossTrack / s.length;
    m.lag += x.lag / s.length;
    m.headingExcess += x.headingExcess / s.length;
    m.parkedMove += x.parkedMove / s.length;
    m.backward += x.backward / s.length;
  }
  return m;
}

void main() {
  const seeds = [1, 2, 3, 4, 5, 6, 7, 8];
  late _Score oldS, newS, truth;

  setUpAll(() {
    oldS = _mean([for (final s in seeds) _run(_OldGlide.new, s)]);
    newS = _mean([for (final s in seeds) _run(_NewGlide.new, s)]);
    truth = _mean([for (final s in seeds) _run(_TruthDrawer.new, s)]);
    // ignore: avoid_print
    print('truth: $truth\nold:   $oldS\nnew:   $newS');

  });

  test('the car moves without jolts', () {
    expect(newS.accelRms, lessThan(oldS.accelRms * 0.15));
    expect(newS.spikes, lessThan(3));
  });

  test('it no longer weaves or spins', () {
    expect(newS.headingExcess, lessThan(oldS.headingExcess * 0.5));
    // GPS itself is metres off; following it as closely as before is fine.
    expect(newS.crossTrack, lessThan(oldS.crossTrack + 0.3));
  });

  test('a parked car stays put', () {
    expect(newS.parkedMove, lessThan(1.0));
    expect(newS.parkedMove, lessThan(oldS.parkedMove));
  });

  _noSpeedGroup();

  test('it never rolls backwards, and keeps up', () {
    expect(newS.backward, lessThan(oldS.backward));
    expect(newS.lag, lessThan(oldS.lag + 1.5));
  });
}

/// The real car, for scale.
class _TruthDrawer implements _Drawer {
  final path = _drive();
  @override
  void fix(_Fix f) {}
  @override
  (double, double, double) draw(double t) {
    final q = _at(path, t);
    return (q.x, q.y, q.heading);
  }
}

/// Old glide's heading on a phone with no course: it kept the last one.
void _noSpeedGroup() {
  group('a phone with no speed reading (reports 0)', () {
    const seeds = [11, 12, 13, 14, 15, 16];
    late _Score oldS, newS;
    setUpAll(() {
      oldS = _mean([for (final s in seeds) _run(_OldGlide.new, s, noSpeed: true)]);
      newS = _mean([for (final s in seeds) _run(_NewGlide.new, s, noSpeed: true)]);
      // ignore: avoid_print
      print('no speed old: $oldS\nno speed new: $newS');
    });

    test('still moves smoothly and keeps up', () {
      expect(newS.accelRms, lessThan(oldS.accelRms * 0.3));
      expect(newS.spikes, lessThan(oldS.spikes * 0.2));
      expect(newS.lag, lessThan(oldS.lag + 1.5));
      // Without a speed reading the velocity comes from the noisy fixes, so
      // the car weaves a little more than gliding fix to fix did (about 2 m).
      // Phones report speed while driving; this is mostly the simulator.
      expect(newS.crossTrack, lessThan(oldS.crossTrack + 2.5));
    });
  });
}
