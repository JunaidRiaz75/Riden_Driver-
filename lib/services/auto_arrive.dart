import 'dart:async';
import 'dart:convert';

import 'package:riden_driver_app/models/gps_fix.dart';
import 'package:riden_driver_app/utils/api_error.dart';
import 'package:riden_driver_app/utils/geo_distance.dart';

/// What `POST /driver-rides/{id}/arrived {"source":"auto", ...}` answered
/// (API #269).
enum AutoArriveOutcome {
  /// 2xx: the driver is marked arrived.
  arrived,

  /// 409 AUTO_ARRIVE_DISABLED: the market has it off. Stop trying for this
  /// ride, silently; arriving stays a manual tap.
  disabled,

  /// 409 AUTO_ARRIVE_REJECTED: the server did not accept this position (the
  /// reason says why). Keep watching.
  rejected,

  /// An API that does not understand the body (400/404/405/415/422): manual
  /// only.
  unsupported,

  /// 409 RIDE_STATE_CHANGED: the ride moved on (cancelled, already arrived).
  stateChanged,

  /// No answer, a 5xx, or the call was already in flight.
  failed,
}

class AutoArriveResult {
  const AutoArriveResult(this.outcome, {this.reason});

  final AutoArriveOutcome outcome;

  /// The server's reason on [AutoArriveOutcome.rejected].
  final String? reason;
}

/// Reads the answer to the auto-arrive POST (see [AutoArriveOutcome]).
AutoArriveResult classifyAutoArriveResponse(int status, String body) {
  if (status == 200 || status == 201) {
    return const AutoArriveResult(AutoArriveOutcome.arrived);
  }
  if (status == 409) {
    final code = apiErrorCode(body);
    bool has(String c) => code == c || body.contains(c);
    if (has('AUTO_ARRIVE_DISABLED')) {
      return const AutoArriveResult(AutoArriveOutcome.disabled);
    }
    if (has('AUTO_ARRIVE_REJECTED')) {
      return AutoArriveResult(
        AutoArriveOutcome.rejected,
        reason: _reasonOf(body),
      );
    }
    if (has(rideStateChangedCode)) {
      return const AutoArriveResult(AutoArriveOutcome.stateChanged);
    }
    return const AutoArriveResult(AutoArriveOutcome.failed);
  }
  if (const {400, 404, 405, 415, 422}.contains(status)) {
    return const AutoArriveResult(AutoArriveOutcome.unsupported);
  }
  return const AutoArriveResult(AutoArriveOutcome.failed);
}

String? _reasonOf(String body) {
  try {
    final data = json.decode(body);
    if (data is! Map) return null;
    final detail = data['detail'];
    final r = (detail is Map ? detail['reason'] : null) ?? data['reason'];
    final text = r?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  } catch (_) {
    return null;
  }
}

/// How one GPS reading fares against the auto-arrive rules.
enum AutoArriveVerdict {
  /// Outside the pickup radius.
  farAway,

  /// Inside, but the fix is not trustworthy (accuracy worse than 12 m, or no
  /// speed reading). The smoothing window is cleared.
  badGps,

  /// Inside on a good fix, still collecting the three readings.
  settling,

  /// The smoothed speed is above the limit: still moving.
  tooFast,

  /// All rules met.
  ready,
}

class AutoArriveReading {
  const AutoArriveReading(this.verdict, {this.accuracyM, this.speedKmh});

  final AutoArriveVerdict verdict;
  final double? accuracyM;

  /// The 3-reading smoothed speed, km/h.
  final double? speedKmh;

  bool get ready => verdict == AutoArriveVerdict.ready;
}

/// The auto-arrive rules, as pure logic:
///
///  * within [radiusM] (40 m) of the pickup,
///  * GPS accuracy at most [maxAccuracyM] (12 m) on every reading,
///  * the mean speed of the last [window] (3) readings at most [maxSpeedKmh]
///    (8 km/h).
///
/// A reading that is outside the radius, or whose fix is bad, restarts the
/// window: three good readings in a row are always required. A reading with
/// no usable speed is a bad fix. Never auto-arrive on bad GPS.
class AutoArriveGate {
  AutoArriveGate({
    this.radiusM = 40,
    this.maxAccuracyM = 12,
    this.maxSpeedKmh = 8,
    this.window = 3,
  });

  final double radiusM;
  final double maxAccuracyM;
  final double maxSpeedKmh;
  final int window;

  final List<double> _speeds = [];

  AutoArriveReading evaluate(GpsFix fix, {required double distanceM}) {
    if (distanceM.isNaN || distanceM > radiusM) {
      _speeds.clear();
      return const AutoArriveReading(AutoArriveVerdict.farAway);
    }
    final accuracyOk =
        fix.accuracyM.isFinite && fix.accuracyM > 0 && fix.accuracyM <= maxAccuracyM;
    final speedOk = fix.speedMps.isFinite && fix.speedMps >= 0;
    if (!accuracyOk || !speedOk) {
      _speeds.clear();
      return const AutoArriveReading(AutoArriveVerdict.badGps);
    }
    _speeds.add(fix.speedKmh);
    if (_speeds.length > window) _speeds.removeAt(0);
    if (_speeds.length < window) {
      return AutoArriveReading(
        AutoArriveVerdict.settling,
        accuracyM: fix.accuracyM,
      );
    }
    final mean = _speeds.reduce((a, b) => a + b) / _speeds.length;
    return AutoArriveReading(
      mean <= maxSpeedKmh ? AutoArriveVerdict.ready : AutoArriveVerdict.tooFast,
      accuracyM: fix.accuracyM,
      speedKmh: mean,
    );
  }

  void reset() => _speeds.clear();
}

/// Watches GPS near a pickup and calls the server's auto-arrive when the
/// [AutoArriveGate] passes.
///
///  * 409 AUTO_ARRIVE_DISABLED: silent stop for this ride (manual stays).
///  * 409 AUTO_ARRIVE_REJECTED: keeps watching, after a short pause.
///  * an API without body support: manual only, for every ride until restart.
///  * a failed call (no network, 5xx): pauses [failPause], and gives up on the
///    ride after [maxFailures] tries. A manual Arrive tap always still works.
class AutoArriveController {
  AutoArriveController({
    required Stream<GpsFix> fixes,
    required this.post,
    required this.pickup,
    this.onArrived,
    this.onRejected,
    AutoArriveGate? gate,
    DateTime Function()? now,
    this.rejectPause = const Duration(seconds: 10),
    this.failPause = const Duration(seconds: 15),
    this.maxFailures = 3,
  }) : _fixes = fixes,
       gate = gate ?? AutoArriveGate(),
       _now = now ?? DateTime.now;

  /// Set once an API answered that it does not support the body: no ride is
  /// auto-arrived again until the app restarts.
  static bool unsupportedApi = false;

  /// Calls the server with the position's accuracy (m) and smoothed speed
  /// (km/h).
  final Future<AutoArriveResult> Function(double accuracyM, double speedKmh)
  post;

  /// The pickup point, `[lat, lng]`, read on every fix (it can change).
  final List<double> Function() pickup;
  final void Function()? onArrived;
  final void Function(String? reason)? onRejected;
  final AutoArriveGate gate;
  final DateTime Function() _now;
  final Duration rejectPause;
  final Duration failPause;
  final int maxFailures;
  final Stream<GpsFix> _fixes;

  StreamSubscription<GpsFix>? _sub;
  bool _inFlight = false;
  bool _finished = false;
  int _failures = 0;
  DateTime? _pausedUntil;

  /// True while the controller is listening.
  bool get isWatching => _sub != null;

  /// True once this ride is settled (arrived, disabled, unsupported, gave up).
  bool get isFinished => _finished;

  void start() {
    if (unsupportedApi) {
      _finished = true;
      return;
    }
    _sub ??= _fixes.listen(_onFix);
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
  }

  /// Gives up on this ride (the driver said the location is wrong).
  void disable() {
    _finished = true;
    stop();
  }

  Future<void> _onFix(GpsFix fix) async {
    if (_finished || _inFlight) return;
    final p = pickup();
    if (p.length < 2 || (p[0] == 0 && p[1] == 0)) return;
    final reading = gate.evaluate(
      fix,
      distanceM: geoDistanceMeters(fix.lat, fix.lng, p[0], p[1]),
    );
    if (!reading.ready) return;
    final until = _pausedUntil;
    if (until != null && _now().isBefore(until)) return;

    _inFlight = true;
    AutoArriveResult result;
    try {
      result = await post(
        _round1(reading.accuracyM ?? fix.accuracyM),
        _round1(reading.speedKmh ?? fix.speedKmh),
      );
    } catch (_) {
      result = const AutoArriveResult(AutoArriveOutcome.failed);
    } finally {
      _inFlight = false;
    }
    _settle(result);
  }

  void _settle(AutoArriveResult result) {
    switch (result.outcome) {
      case AutoArriveOutcome.arrived:
        _finished = true;
        stop();
        onArrived?.call();
      case AutoArriveOutcome.disabled:
      case AutoArriveOutcome.stateChanged:
        disable();
      case AutoArriveOutcome.unsupported:
        unsupportedApi = true;
        disable();
      case AutoArriveOutcome.rejected:
        gate.reset();
        _pausedUntil = _now().add(rejectPause);
        onRejected?.call(result.reason);
      case AutoArriveOutcome.failed:
        _failures++;
        if (_failures >= maxFailures) {
          disable();
        } else {
          _pausedUntil = _now().add(failPause);
        }
    }
  }

  static double _round1(double v) => (v * 10).roundToDouble() / 10;
}
