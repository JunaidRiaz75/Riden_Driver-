import 'dart:math' as math;

import 'map_types.dart';

/// Where to draw the driver's car between GPS fixes, from a real (noisy)
/// GPS feed.
///
/// The live glide used to start a new straight line at every fix, from where
/// the car was drawn to the fix pushed ahead by speed along the GPS course.
/// On a real phone that was neither stable nor smooth:
/// - every fix changed the car's speed and direction at once, so it moved in
///   one-second surges, and the follow camera surged with it;
/// - the push-ahead (up to 40 m) followed the raw course, so a few degrees of
///   course noise swung the target metres sideways and the car weaved;
/// - position noise of a few metres moved a parked car, and a stopped
///   phone's course (often 0 = north on Android) spun it.
///
/// This keeps a smoothed position and velocity (an alpha-beta filter that
/// trusts an accurate fix more than a poor one, with the GPS speed and
/// course fused in while moving). The car is drawn from it with projective
/// velocity blending: after a fix the drawn path bends from the old motion
/// into the new one over about one fix interval, so position and speed both
/// stay continuous. Between fixes it dead-reckons; a fix that doesn't come
/// stops it gently. A parked car stays put within the fix accuracy.
///
/// Pure maths on an injected clock (pass the time in), so it is testable.
class LiveCarSmoother {
  /// Largest speed taken as a car (~144 km/h); more is bad data.
  static const double maxSpeed = 40.0;

  /// Below this the GPS course is noise, so it is neither fused nor drawn.
  static const double courseMinSpeed = 2.0;

  /// Parked GPS wander smaller than this never moves the car.
  static const double parkedWanderMetres = 20.0;

  /// GPS speed under this means stopped.
  static const double stoppedSpeed = 0.5;

  /// A fix this far from where the car is drawn is a relocation (tunnel,
  /// parkade, first fix after a long gap): the car is placed there.
  static const double jumpMetres = 80.0;

  /// Fix intervals are measured, but kept in these bounds.
  static const double _minInterval = 0.25;
  static const double _maxInterval = 3.0;

  /// The car dead-reckons for this many intervals past a fix, then slows to
  /// a stop over [_coastSecs]. Phones skip a fix now and then: one missing
  /// fix must not show as the car easing off and surging back.
  static const double _holdIntervals = 2.5;
  static const double _coastSecs = 1.5;

  /// How hard a fix pulls the position: alpha = k / (k + accuracy), so a
  /// 5 m fix moves the car about a third of the way to it. The rest comes
  /// from the speed and course, which GPS measures far more steadily.
  static const double _alphaScale = 3.0;

  /// Firmest push a correction slide gives the car, m/s² (a firm brake).
  static const double _maxBlendAccel = 8.0;

  // Local flat frame (metres east/north of [_origin]).
  LatLng? _origin;
  double _cosLat = 1;

  // Filter state at the last fix.
  double _px = 0, _py = 0, _vx = 0, _vy = 0;
  double _fixT = 0; // seconds, on the caller's clock
  double _interval = 1.0;
  bool _stopped = true;

  // Blend from the drawn motion at the last fix into the filter's motion.
  double _b0x = 0, _b0y = 0, _bv0x = 0, _bv0y = 0;
  // Travel velocity at the last fix (what the car faced along).
  double _m0x = 0, _m0y = 0;
  double _blendSecs = 0;

  double? _heading;
  bool _hasFix = false;

  // Recent raw fixes (t, x, y), and whether this phone's speed reading is a
  // stand-in 0.
  final List<(double, double, double)> _raw = [];
  bool _speedBogus = false;

  /// Raw travel is measured over at least this long.
  static const double _travelSecs = 3.0;

  /// Records a raw fix and returns the velocity of the raw fixes over the
  /// last [_travelSecs] or more (null until there is that much history).
  ({double vx, double vy, double rate, double secs})? _rawTravel(
    double x,
    double y,
    double t,
  ) {
    _raw.add((t, x, y));
    while (_raw.length > 2 && t - _raw[1].$1 >= _travelSecs) {
      _raw.removeAt(0);
    }
    final first = _raw.first;
    final secs = t - first.$1;
    if (secs < _travelSecs * 0.8) return null;
    final vx = (x - first.$2) / secs, vy = (y - first.$3) / secs;
    return (vx: vx, vy: vy, rate: _speed(vx, vy), secs: secs);
  }

  /// Raw fixes moving faster than this (m/s) while the speed says 0 mean
  /// the speed reading is missing, not that the car stopped.
  static const double _bogusRate = 4.0;

  bool get hasFix => _hasFix;

  /// Forget everything; the next fix places the car.
  void reset() {
    _hasFix = false;
    _origin = null;
    _heading = null;
  }

  /// Puts the car at [pos] (first fix, or a relocation), moving at
  /// [speedMps] along [heading] when both are real, else still.
  void place(
    LatLng pos,
    double atSecs, {
    double? heading,
    double speedMps = 0,
  }) {
    _origin = pos;
    _cosLat = math.cos(pos.latitude * math.pi / 180);
    _px = 0;
    _py = 0;
    _vx = 0;
    _vy = 0;
    _raw.clear();
    _fixT = atSecs;
    _interval = 1.0;
    _stopped = true;
    _b0x = 0;
    _b0y = 0;
    _bv0x = 0;
    _bv0y = 0;
    _m0x = 0;
    _m0y = 0;
    _blendSecs = 0;
    if (heading != null && heading.isFinite && heading >= 0) {
      _heading = heading % 360;
      if (speedMps.isFinite && speedMps >= courseMinSpeed) {
        final v = math.min(speedMps, maxSpeed);
        final c = heading * math.pi / 180;
        _vx = v * math.sin(c);
        _vy = v * math.cos(c);
        _stopped = false;
      }
    }
    _hasFix = true;
  }

  /// A GPS fix at [atSecs]. [speedMps] < 0 or [course] < 0 mean unknown
  /// (iOS reports -1). [accuracyM] is the fix's horizontal accuracy.
  ///
  /// Returns false when the fix was a relocation and the car was placed.
  bool addFix(
    LatLng pos,
    double atSecs, {
    double accuracyM = 10,
    double speedMps = -1,
    double course = -1,
  }) {
    if (!_hasFix) {
      place(pos, atSecs, heading: course, speedMps: speedMps);
      return false;
    }
    final drawn = _drawn(atSecs);
    final z = _toLocal(pos);
    final dxDrawn = z.$1 - drawn.$1, dyDrawn = z.$2 - drawn.$2;
    if (math.sqrt(dxDrawn * dxDrawn + dyDrawn * dyDrawn) > jumpMetres) {
      place(pos, atSecs, heading: course, speedMps: speedMps);
      return false;
    }

    final dt = (atSecs - _fixT).clamp(_minInterval, _maxInterval).toDouble();
    // Filter prediction at this fix (dead-reckoned the way the car was drawn).
    final reck = _reckonSecs(atSecs - _fixT);
    final ppx = _px + _vx * reck, ppy = _py + _vy * reck;
    final rx = z.$1 - ppx, ry = z.$2 - ppy;

    final acc = accuracyM.isFinite && accuracyM > 0 ? accuracyM : 10.0;
    // How the raw fixes themselves travelled over the last few seconds (a
    // single fix-to-fix step is mostly noise).
    final travel = _rawTravel(z.$1, z.$2, atSecs);
    // Some phones (and the simulator) report speed 0 when they have no speed
    // reading at all. A "0" while the fixes plainly travel is that, not a
    // stop: ignore the speed until the phone reports a real one.
    if (speedMps.isFinite && speedMps >= stoppedSpeed) {
      _speedBogus = false;
    } else if (speedMps.isFinite &&
        speedMps >= 0 &&
        travel != null &&
        travel.rate > math.max(_bogusRate, (2 * acc + 5) / travel.secs)) {
      _speedBogus = true;
    }
    final speedKnown = speedMps.isFinite && speedMps >= 0 && !_speedBogus;
    final stoppedNow = speedKnown
        ? speedMps < stoppedSpeed
        : travel != null && travel.rate < 1.2;

    // Parked (GPS speed says so): a parked phone's position wanders well
    // past its stated accuracy, so wander within three times that (at least
    // [parkedWanderMetres]) is not movement. Pulling away shows up in the
    // GPS speed first, which ends this at once.
    if (stoppedNow && _stopped) {
      final wander = math.sqrt(
        (z.$1 - _px) * (z.$1 - _px) + (z.$2 - _py) * (z.$2 - _py),
      );
      if (wander < math.max(parkedWanderMetres, 3 * acc)) {
        _rebase(atSecs, drawn, 0, 0, _px, _py, dt);
        return true;
      }
    }

    // Accurate fixes pull harder. beta = alpha^2 / (2 - alpha) keeps the
    // position/velocity pair critically damped.
    // With no speed reading the velocity is a guess, so the fixes pull
    // harder.
    final k = speedKnown ? _alphaScale : 3 * _alphaScale;
    final alpha = (k / (k + acc)).clamp(0.15, 0.6).toDouble();
    final beta = alpha * alpha / (2 - alpha);
    var nx = ppx + alpha * rx, ny = ppy + alpha * ry;
    var nvx = _vx + beta * rx / dt, nvy = _vy + beta * ry / dt;

    if (speedKnown && speedMps >= courseMinSpeed && course.isFinite &&
        course >= 0) {
      // Moving with a real course: pull the velocity toward what GPS
      // measured (Doppler speed and course are much steadier than positions).
      final c = course * math.pi / 180;
      final mx = speedMps * math.sin(c), my = speedMps * math.cos(c);
      nvx += 0.6 * (mx - nvx);
      nvy += 0.6 * (my - nvy);
    } else if (!speedKnown && !stoppedNow && travel != null) {
      // No usable speed: the fixes' own travel over the last few seconds is
      // the velocity reading (noisier, so it pulls less).
      nvx += 0.5 * (travel.vx - nvx);
      nvy += 0.5 * (travel.vy - nvy);
    } else if (speedKnown) {
      // Speed only: keep the direction, take the measured speed.
      final s = _speed(nvx, nvy);
      if (s > 0.01) {
        final k = (s + 0.6 * (speedMps - s)) / s;
        nvx *= k;
        nvy *= k;
      }
    }
    if (stoppedNow) {
      nvx *= 0.2;
      nvy *= 0.2;
    }
    final s = _speed(nvx, nvy);
    if (s > maxSpeed) {
      nvx *= maxSpeed / s;
      nvy *= maxSpeed / s;
    }
    _stopped = stoppedNow && _speed(nvx, nvy) < stoppedSpeed;
    if (_stopped) {
      // The blend slows the car into the stop; no creeping after it.
      nvx = 0;
      nvy = 0;
    }
    _rebase(atSecs, drawn, nvx, nvy, nx, ny, dt);
    return true;
  }

  void _rebase(
    double atSecs,
    (double, double, double, double, double, double) drawn,
    double vx,
    double vy,
    double px,
    double py,
    double dt,
  ) {
    _b0x = drawn.$1;
    _b0y = drawn.$2;
    _bv0x = drawn.$3;
    _bv0y = drawn.$4;
    _m0x = drawn.$5;
    _m0y = drawn.$6;
    _px = px;
    _py = py;
    _vx = vx;
    _vy = vy;
    _fixT = atSecs;
    _interval = dt;
    // Bend into the new motion over about one interval: shorter would show
    // the correction as a lurch, longer would trail the real position. A big
    // correction (after a missed fix, say) takes longer, so the slide that
    // takes it up never pushes the car harder than [_maxBlendAccel].
    final ox = px - drawn.$1, oy = py - drawn.$2;
    final dvx = vx - drawn.$3, dvy = vy - drawn.$4;
    final gap = math.sqrt(ox * ox + oy * oy);
    final dv = math.sqrt(dvx * dvx + dvy * dvy);
    final forGap = math.sqrt(6 * gap / _maxBlendAccel);
    final forDv = 1.5 * dv / _maxBlendAccel;
    _blendSecs = math
        .max(dt.clamp(0.4, 1.2).toDouble(), math.max(forGap, forDv))
        .clamp(0.4, 2.5)
        .toDouble();
  }

  /// Seconds of dead reckoning [since] seconds after a fix: full speed for
  /// [_holdIntervals] intervals, then slowing evenly to a stop.
  double _reckonSecs(double since) {
    if (since <= 0) return 0;
    final hold = _interval * _holdIntervals;
    if (since <= hold) return since;
    final t = math.min(since - hold, _coastSecs);
    return hold + t - t * t / (2 * _coastSecs);
  }

  double _reckonRate(double since) {
    final hold = _interval * _holdIntervals;
    if (since <= hold) return 1;
    final t = since - hold;
    return t >= _coastSecs ? 0 : 1 - t / _coastSecs;
  }

  /// Drawn position and velocity (x, y, vx, vy) at [atSecs], in metres.
  (double, double, double, double) _drawnState(double atSecs) {
    final d = _drawn(atSecs);
    return (d.$1, d.$2, d.$3, d.$4);
  }

  /// [_drawnState] plus the travel velocity (mx, my): the velocity without
  /// the slide that takes up a fix's correction. The car faces along it, so
  /// GPS noise moves the car a little but doesn't turn it.
  (double, double, double, double, double, double) _drawn(double atSecs) {
    final since = math.max(0.0, atSecs - _fixT);
    final rate = _reckonRate(since);
    final reck = _reckonSecs(since);
    final fx = _px + _vx * reck, fy = _py + _vy * reck;
    final fvx = _vx * rate, fvy = _vy * rate;
    if (_blendSecs <= 0 || since >= _blendSecs) {
      return (fx, fy, fvx, fvy, fvx, fvy);
    }
    final u = since / _blendSecs;
    // Old motion carried on, its velocity turning linearly into the new one.
    final bvx = _bv0x + (fvx - _bv0x) * u, bvy = _bv0y + (fvy - _bv0y) * u;
    final ox = _b0x + bvx * since, oy = _b0y + bvy * since;
    // Smoothstep weight: zero slope at both ends, so the car's speed is
    // continuous where the blend starts and where it hands over.
    final w = u * u * (3 - 2 * u);
    final dw = 6 * u * (1 - u) / _blendSecs;
    final x = ox + (fx - ox) * w, y = oy + (fy - oy) * w;
    // d/dt of the old path: bv + (dbv/dt) * since.
    final ovx = bvx + (fvx - _bv0x) / _blendSecs * since;
    final ovy = bvy + (fvy - _bv0y) / _blendSecs * since;
    final vx = ovx + (fvx - ovx) * w + (fx - ox) * dw;
    final vy = ovy + (fvy - ovy) * w + (fy - oy) * dw;
    final mx = _m0x + (fvx - _m0x) * w, my = _m0y + (fvy - _m0y) * w;
    return (x, y, vx, vy, mx, my);
  }

  /// Where to draw the car at [atSecs], the direction it is moving (held
  /// while it is slower than [courseMinSpeed], null before any motion) and
  /// its speed in m/s.
  ({LatLng position, double? heading, double speed}) sample(double atSecs) {
    final o = _origin;
    if (!_hasFix || o == null) {
      return (position: const LatLng(0, 0), heading: _heading, speed: 0);
    }
    final d = _drawn(atSecs);
    final speed = _speed(d.$3, d.$4);
    if (_speed(d.$5, d.$6) >= courseMinSpeed) {
      _heading = (math.atan2(d.$5, d.$6) * 180 / math.pi + 360) % 360;
    }
    return (position: _toLatLng(d.$1, d.$2), heading: _heading, speed: speed);
  }

  /// True once the car has stopped moving (and won't until the next fix).
  bool settledAt(double atSecs) {
    if (!_hasFix) return true;
    final d = _drawnState(atSecs);
    final since = math.max(0.0, atSecs - _fixT);
    final reck = _reckonSecs(since);
    final fx = _px + _vx * reck, fy = _py + _vy * reck;
    final left = _speed(fx - d.$1, fy - d.$2);
    return _speed(d.$3, d.$4) < 0.05 &&
        left < 0.05 &&
        _speed(_vx, _vy) * _reckonRate(since) < 0.05;
  }

  static double _speed(double vx, double vy) => math.sqrt(vx * vx + vy * vy);

  static const double _mPerDegLat = 111320.0;

  (double, double) _toLocal(LatLng p) {
    final o = _origin!;
    return (
      (p.longitude - o.longitude) * _mPerDegLat * _cosLat,
      (p.latitude - o.latitude) * _mPerDegLat,
    );
  }

  LatLng _toLatLng(double x, double y) {
    final o = _origin!;
    return LatLng(
      o.latitude + y / _mPerDegLat,
      o.longitude + x / (_mPerDegLat * _cosLat),
    );
  }
}
