import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/models/drive_report.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/timer_factory.dart';

/// One answer from `GET /rides/{id}/drive-report`.
sealed class DriveReportFetch {
  const DriveReportFetch();
}

/// The server answered with a report (which may still say `ready: false`).
class DriveReportFetched extends DriveReportFetch {
  const DriveReportFetched(this.report);
  final DriveReport report;
}

/// There is no report for this ride (403 / 404) — asking again won't help.
class DriveReportMissing extends DriveReportFetch {
  const DriveReportMissing();
}

/// Network error, 5xx, or a body that could not be read — worth another try.
class DriveReportFetchFailed extends DriveReportFetch {
  const DriveReportFetchFailed();
}

/// How a poll ended.
sealed class DriveReportOutcome {
  const DriveReportOutcome();
}

class DriveReportReady extends DriveReportOutcome {
  const DriveReportReady(this.report);
  final DriveReport report;
}

/// Gave up waiting: the report was still not ready after the cap, or the
/// server kept failing. Not an error — the driver can look again later.
class DriveReportNotReady extends DriveReportOutcome {
  const DriveReportNotReady();
}

/// The server has no report for this ride.
class DriveReportUnavailable extends DriveReportOutcome {
  const DriveReportUnavailable();
}

class DriveReportCancelled extends DriveReportOutcome {
  const DriveReportCancelled();
}

/// Turns the HTTP answer into a [DriveReportFetch].
DriveReportFetch interpretDriveReportResponse(http.Response res) {
  switch (res.statusCode) {
    case 200:
      try {
        final body = json.decode(res.body);
        if (body is! Map) return const DriveReportFetchFailed();
        return DriveReportFetched(DriveReport.fromJson(Map<String, dynamic>.from(body)));
      } catch (_) {
        return const DriveReportFetchFailed();
      }
    case 403:
    case 404:
      return const DriveReportMissing();
    default:
      return const DriveReportFetchFailed();
  }
}

typedef DriveReportFetcher = Future<DriveReportFetch> Function(String rideId);

Future<DriveReportFetch> _httpFetch(String rideId) async {
  try {
    final res = await authedGet(
      Uri.parse(ApiConstants.driveReportEndpoint(rideId)),
      timeout: const Duration(seconds: 15),
    );
    return interpretDriveReportResponse(res);
  } catch (_) {
    return const DriveReportFetchFailed();
  }
}

/// A running poll for one ride's report. [cancel] it when the driver leaves
/// the screen that wanted it.
class DriveReportPoll {
  DriveReportPoll._(this.rideId);

  /// An already-finished poll (used when the answer is cached).
  DriveReportPoll._done(this.rideId, DriveReportOutcome outcome) {
    _finish(outcome);
  }

  final String rideId;
  final Completer<DriveReportOutcome> _result = Completer<DriveReportOutcome>();
  Timer? _sleeper;
  Completer<void>? _wake;
  bool _cancelled = false;

  Future<DriveReportOutcome> get result => _result.future;
  bool get isCancelled => _cancelled;
  bool get isFinished => _result.isCompleted;

  /// Stops polling now (including a pending wait) and resolves [result] with
  /// [DriveReportCancelled]. A no-op once finished.
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _sleeper?.cancel();
    _sleeper = null;
    final wake = _wake;
    if (wake != null && !wake.isCompleted) wake.complete();
    _finish(const DriveReportCancelled());
  }

  void _finish(DriveReportOutcome outcome) {
    if (!_result.isCompleted) _result.complete(outcome);
  }

  Future<void> _sleep(TimerFactory timer, Duration d) {
    final wake = Completer<void>();
    _wake = wake;
    _sleeper = timer(d, () {
      if (!wake.isCompleted) wake.complete();
    });
    return wake.future;
  }
}

/// Fetches and waits for post-drive reports.
///
/// The analysis runs after a ride completes, so a report is usually not ready
/// for the first couple of minutes. [poll]/[watch] ask again after the server's
/// `retry_after_s` (bounded to [minRetry]..[maxRetry]) for at most [maxWait]
/// (7 minutes),
/// and stop at once when cancelled, when the report is ready, when the server
/// says there is none, or after [maxConsecutiveFailures] failed requests in a
/// row.
class DriveReportService {
  DriveReportService.custom({
    required DriveReportFetcher fetch,
    required TimerFactory timer,
    DateTime Function()? now,
    // The server turns a still-unfinished report into a partial one at 5 min;
    // wait a little past that so it is not missed.
    this.maxWait = const Duration(minutes: 7),
    this.defaultRetry = const Duration(seconds: 20),
    this.minRetry = const Duration(seconds: 5),
    this.maxRetry = const Duration(seconds: 60),
    this.maxConsecutiveFailures = 6,
  })  : _fetch = fetch,
        _timer = timer,
        _now = now ?? DateTime.now;

  DriveReportService._() : this.custom(fetch: _httpFetch, timer: Timer.new);

  static final DriveReportService I = DriveReportService._();

  final DriveReportFetcher _fetch;
  final TimerFactory _timer;
  final DateTime Function() _now;

  final Duration maxWait;
  final Duration defaultRetry;
  final Duration minRetry;
  final Duration maxRetry;
  final int maxConsecutiveFailures;

  final Map<String, DriveReport> _ready = {};
  final Map<String, DriveReportPoll> _watches = {};

  /// Rides with a screen currently waiting on them (how many).
  final Map<String, int> _viewing = {};
  final StreamController<DriveReport> _readyController =
      StreamController<DriveReport>.broadcast();

  /// Reports that became ready while the driver was not looking at them (the
  /// background [watch]). The UI turns each into a quiet "your report is
  /// ready" banner.
  Stream<DriveReport> get readyReports => _readyController.stream;

  /// A report already fetched this session, if any.
  DriveReport? cached(String rideId) => _ready[rideId];

  /// What the booking calls when a ride ends. Ships dark: while
  /// FeatureFlags.driveReport is off this does nothing at all (no polling, no
  /// request, no banner) and returns null; otherwise it is [watch].
  DriveReportPoll? watchIfEnabled(String rideId) =>
      FeatureFlags.driveReport ? watch(rideId) : null;

  /// Starts waiting for [rideId]'s report in the background, right after a ride
  /// completes. Announces on [readyReports] when it lands. One watch per ride.
  DriveReportPoll watch(String rideId) {
    final cached = _ready[rideId];
    if (cached != null) return DriveReportPoll._done(rideId, DriveReportReady(cached));
    final existing = _watches[rideId];
    if (existing != null && !existing.isFinished) return existing;
    final poll = _start(rideId);
    _watches[rideId] = poll;
    unawaited(poll.result.then((outcome) {
      if (identical(_watches[rideId], poll)) _watches.remove(rideId);
      // No banner for a report the driver is already looking at; if they have
      // left the screen by now, the banner still comes.
      final beingViewed = (_viewing[rideId] ?? 0) > 0;
      if (outcome is DriveReportReady && !beingViewed && !_readyController.isClosed) {
        _readyController.add(outcome.report);
      }
    }));
    return poll;
  }

  /// Waits for [rideId]'s report on behalf of a screen the driver has open. The
  /// background [watch] keeps running alongside (so if the driver leaves before
  /// the report lands, the "ready" banner still comes); the caller owns the
  /// returned poll and must [DriveReportPoll.cancel] it on leaving.
  DriveReportPoll poll(String rideId) {
    final cached = _ready[rideId];
    if (cached != null) return DriveReportPoll._done(rideId, DriveReportReady(cached));
    _viewing[rideId] = (_viewing[rideId] ?? 0) + 1;
    final poll = _start(rideId);
    unawaited(poll.result.whenComplete(() {
      final left = (_viewing[rideId] ?? 1) - 1;
      if (left <= 0) {
        _viewing.remove(rideId);
      } else {
        _viewing[rideId] = left;
      }
    }));
    return poll;
  }

  DriveReportPoll _start(String rideId) {
    final poll = DriveReportPoll._(rideId);
    unawaited(_run(poll));
    return poll;
  }

  Future<void> _run(DriveReportPoll p) async {
    final started = _now();
    var failures = 0;
    while (true) {
      if (p._cancelled) return;
      DriveReportFetch fetched;
      try {
        fetched = await _fetch(p.rideId);
      } catch (_) {
        fetched = const DriveReportFetchFailed();
      }
      if (p._cancelled) return;

      Duration wait;
      switch (fetched) {
        case DriveReportFetched(:final report):
          failures = 0;
          if (report.ready) {
            _ready[p.rideId] = report;
            p._finish(DriveReportReady(report));
            return;
          }
          if (report.unavailable) {
            // The server says there will never be one: stop asking.
            p._finish(const DriveReportUnavailable());
            return;
          }
          wait = Duration(seconds: report.retryAfterS ?? defaultRetry.inSeconds);
        case DriveReportMissing():
          p._finish(const DriveReportUnavailable());
          return;
        case DriveReportFetchFailed():
          failures++;
          if (failures >= maxConsecutiveFailures) {
            p._finish(const DriveReportNotReady());
            return;
          }
          wait = defaultRetry;
      }

      if (wait < minRetry) wait = minRetry;
      if (wait > maxRetry) wait = maxRetry;
      // Do not start a wait that would carry us past the cap.
      if (_now().difference(started) + wait > maxWait) {
        p._finish(const DriveReportNotReady());
        return;
      }
      await p._sleep(_timer, wait);
    }
  }

  /// Stops every background watch (logout).
  void cancelAll() {
    for (final w in _watches.values.toList()) {
      w.cancel();
    }
    _watches.clear();
  }

  /// Logout: stop waiting and forget what this session fetched.
  void clear() {
    cancelAll();
    _ready.clear();
  }

  @visibleForTesting
  Future<void> dispose() async {
    clear();
    await _readyController.close();
  }
}
