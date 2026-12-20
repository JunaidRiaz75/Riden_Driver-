import 'dart:convert';

import 'package:riden_driver_app/models/ride_ending.dart';
import 'package:riden_driver_app/utils/api_error.dart';

/// What POST /driver-rides/{id}/no-show answered.
///
/// The server is the only authority on whether a no-show may be reported:
///   * 200: the ride is closed (CANCELLED, cancelled_by "system", no_show),
///     with `no_show_charge_mode` saying whether the passenger was charged.
///   * 404: the feature is off on this server (NO_SHOW_ENABLED) — or the ride
///     is gone. Either way the button is hidden for the rest of the session.
///   * 409 `no_show_too_early` {wait_minutes, seconds_left}: wait longer.
///   * 409 `no_show_not_arrived`: only after Arrive.
///   * any other 409: the ride just changed.
///
/// [kept]: a trip check asked the driver to look around and they chose to
/// keep waiting. Nothing was reported.
enum NoShowResult {
  recorded,
  unavailable,
  tooEarly,
  notArrived,
  conflict,
  failed,
  kept,
}

class NoShowOutcome {
  const NoShowOutcome(
    this.result, {
    this.message = '',
    this.secondsLeft,
    this.waitMinutes,
    this.chargeMode,
    this.feeQuoted,
    this.feeCharged,
    this.chargeSkippedReason,
  });

  final NoShowResult result;
  final String message;
  final int? secondsLeft;
  final double? waitMinutes;

  /// The ride's `no_show_charge_mode` on success (API #208): "log_only" (the
  /// fee was computed and recorded, nothing charged) or "charge". Null from
  /// a server without the two-step no-show.
  final String? chargeMode;
  final double? feeQuoted;
  final double? feeCharged;
  final String? chargeSkippedReason;

  static const modeLogOnly = 'log_only';
  static const modeCharge = 'charge';

  static const _failed = 'Could not report the no-show. Please try again.';

  static const notChargedMessage =
      "No-show recorded. The passenger wasn't charged.";
  static const chargedMessage =
      'No-show recorded. The passenger was charged the no-show fee.';

  /// What the driver is told after a recorded no-show, by charge mode. A
  /// server that doesn't say (today's production) keeps the old wording.
  String get recordedMessage {
    switch (chargeMode) {
      case modeLogOnly:
        return notChargedMessage;
      case modeCharge:
        // "charge" with nothing actually collected (a zero quote) is still
        // "not charged" to the driver.
        final charged = feeCharged;
        return charged != null && charged <= 0
            ? notChargedMessage
            : chargedMessage;
      default:
        return RideEnding.noShowRecorded.message;
    }
  }

  static double? _num(Object? v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

  factory NoShowOutcome.fromResponse(int status, String body) {
    if (status >= 200 && status < 300) {
      Map? ride;
      try {
        final decoded = json.decode(body);
        if (decoded is Map) {
          ride = decoded['ride'] is Map ? decoded['ride'] as Map : decoded;
        }
      } catch (_) {}
      final mode = ride?['no_show_charge_mode']?.toString().trim();
      final skipped = ride?['no_show_charge_skipped_reason']?.toString();
      return NoShowOutcome(
        NoShowResult.recorded,
        chargeMode: (mode == null || mode.isEmpty) ? null : mode,
        feeQuoted: _num(ride?['no_show_fee_quoted']),
        feeCharged: _num(ride?['no_show_fee_charged']),
        chargeSkippedReason: (skipped == null || skipped.isEmpty)
            ? null
            : skipped,
      );
    }
    if (status == 404) {
      return const NoShowOutcome(
        NoShowResult.unavailable,
        message: "No-show reporting isn't available yet. "
            'Use Cancel ride if the passenger never came.',
      );
    }
    dynamic detail;
    try {
      final decoded = json.decode(body);
      if (decoded is Map) detail = decoded['detail'];
    } catch (_) {}
    String text(String fallback) => apiErrorMessage(body, fallback);

    if (status == 409) {
      final code = detail is Map ? detail['code']?.toString() : null;
      if (code == 'no_show_too_early') {
        final left = detail['seconds_left'];
        final wait = detail['wait_minutes'];
        return NoShowOutcome(
          NoShowResult.tooEarly,
          message: text('Please wait a little longer at the pickup.'),
          secondsLeft: left is num ? left.toInt() : int.tryParse('$left'),
          waitMinutes: wait is num ? wait.toDouble() : double.tryParse('$wait'),
        );
      }
      if (code == 'no_show_not_arrived') {
        return NoShowOutcome(
          NoShowResult.notArrived,
          message: text('Tap Arrive at the pickup first.'),
        );
      }
      // RIDE_STATE_CHANGED (K0-3): the controller re-reads the ride.
      return NoShowOutcome(
        NoShowResult.conflict,
        message: code == rideStateChangedCode
            ? rideStateChangedMessage
            : text('This ride just changed. Please try again.'),
      );
    }
    return NoShowOutcome(NoShowResult.failed, message: text(_failed));
  }
}

/// Per-session no-show button state: hidden once the server says the
/// feature isn't there, and counting down when it says "too early".
class NoShowGate {
  bool _hidden = false;
  DateTime? _readyAt;
  String? _rideId;

  /// False after a 404: the server has no no-show; don't offer it again
  /// this session.
  bool get available => !_hidden;

  /// When a "too early" countdown for [rideId] ends, or null.
  DateTime? readyAtFor(String rideId) => rideId == _rideId ? _readyAt : null;

  /// Whole seconds still to wait for [rideId] (0 when it may be tried).
  int secondsLeft(String rideId, DateTime now) {
    final at = readyAtFor(rideId);
    if (at == null) return 0;
    final s = at.difference(now).inMilliseconds / 1000;
    return s <= 0 ? 0 : s.ceil();
  }

  void apply(String rideId, NoShowOutcome outcome, DateTime now) {
    switch (outcome.result) {
      case NoShowResult.unavailable:
        _hidden = true;
        _clear();
      case NoShowResult.tooEarly:
        final left = outcome.secondsLeft;
        _rideId = rideId;
        _readyAt = left == null ? null : now.add(Duration(seconds: left));
      case NoShowResult.recorded:
        _clear();
      case NoShowResult.notArrived:
      case NoShowResult.conflict:
      case NoShowResult.failed:
      case NoShowResult.kept:
        break;
    }
  }

  void _clear() {
    _readyAt = null;
    _rideId = null;
  }

  /// Sign-out: the next driver gets a fresh try.
  void reset() {
    _hidden = false;
    _clear();
  }

  /// "No-show in 2:41" while counting down, else the plain prompt.
  static String labelFor(int secondsLeft) {
    if (secondsLeft <= 0) return "Passenger didn't show up?";
    final m = secondsLeft ~/ 60;
    final s = (secondsLeft % 60).toString().padLeft(2, '0');
    return 'No-show available in $m:$s';
  }
}

/// Whether the arrived sheet's wait countdown (the free-wait timer, or the
/// server's waiting-fee rate in its place) is on screen right now, and for
/// which ride. The no-show call sends `countdown_shown: true` only when it
/// is: decision 2 charges a no-show fee only once the driver app visibly
/// showed the wait, so this must be real UI state, not "the ride is in
/// driver_arrived". The sheet reports it from the widget that draws the
/// countdown ([shown] once it is laid out, [hidden] when it leaves).
class WaitCountdownExposure {
  String? _rideId;

  void shown(String rideId) {
    if (rideId.isNotEmpty) _rideId = rideId;
  }

  void hidden(String rideId) {
    if (_rideId == rideId) _rideId = null;
  }

  /// True while [rideId]'s countdown is on screen.
  bool isShowing(String rideId) => rideId.isNotEmpty && _rideId == rideId;

  void reset() => _rideId = null;
}
