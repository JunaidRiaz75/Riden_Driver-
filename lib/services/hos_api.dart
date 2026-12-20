import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';
import 'package:riden_driver_app/models/lost_item.dart' show parseLostItemTime;
import 'package:riden_driver_app/services/server_offline_service.dart';
import 'package:riden_driver_app/services/smart_routing.dart';

/// Refusal / offline codes of the hours-of-service rules. The 14 h on-duty
/// cycle (HOS_LIMIT_REACHED / HOS_REST_REQUIRED) plus the 13 h driving and
/// 70 h-in-7-days limits (HOS_DRIVING_LIMIT / HOS_WEEKLY_LIMIT, 2026-12-03).
class HosCodes {
  HosCodes._();

  static const limitReached = 'HOS_LIMIT_REACHED';
  static const drivingLimit = 'HOS_DRIVING_LIMIT';
  static const weeklyLimit = 'HOS_WEEKLY_LIMIT';
  static const restRequired = 'HOS_REST_REQUIRED';

  /// Ride-accept refusals: the server's message is shown as is.
  static const acceptRefusals = <String>{
    limitReached,
    drivingLimit,
    weeklyLimit,
  };

  /// The snackbar title for an HOS accept refusal / take-offline, or null
  /// for any other code.
  static String? title(String? code) => switch (code) {
    limitReached || drivingLimit => 'Driving limit reached',
    weeklyLimit => 'Weekly limit reached',
    _ => null,
  };
}

/// Which hours-of-service limit binds (status `limit_reason`).
enum HosLimit { onDuty, driving, weekly }

/// Hours-of-service status from GET /drivers/hos — the same duty clock the
/// ops console shows. All fields mirror the backend contract.
///
/// The 13 h driving and 70 h weekly fields are null on a server that
/// doesn't send them yet: everything then behaves as the 14 h clock alone.
class HosStatus {
  const HosStatus({
    required this.onDutyNow,
    required this.cycleOnDutyS,
    required this.limitS,
    required this.remainingS,
    required this.blockedFromNewRequests,
    required this.blockedFromOnline,
    required this.restElapsedS,
    required this.requiredRestS,
    this.canGoOnlineAt,
    required this.fetchedAt,
    this.cycleDrivingS,
    this.drivingLimitS,
    this.drivingRemainingS,
    this.weeklyOnDutyS,
    this.weeklyLimitS,
    this.weeklyRemainingS,
    this.limitReason,
  });

  final bool onDutyNow;
  final int cycleOnDutyS;
  final int limitS;
  final int remainingS;
  final bool blockedFromNewRequests;
  final bool blockedFromOnline;
  final int restElapsedS;
  final int requiredRestS;
  final DateTime? canGoOnlineAt;
  final DateTime fetchedAt;

  /// Time with a ride (assigned to ended) in the current duty cycle.
  final int? cycleDrivingS;
  final int? drivingLimitS;
  final int? drivingRemainingS;

  /// On-duty time in the last 7 days (168 h).
  final int? weeklyOnDutyS;
  final int? weeklyLimitS;
  final int? weeklyRemainingS;

  /// The limit that blocks new requests (`on_duty` | `driving` | `weekly`),
  /// or null (none, or an older server).
  final HosLimit? limitReason;

  /// The server sends the driving clock.
  bool get hasDriving => drivingLimitS != null && cycleDrivingS != null;

  /// The server sends the 7-day clock.
  bool get hasWeekly => weeklyLimitS != null && weeklyOnDutyS != null;

  int get _drift => DateTime.now().difference(fetchedAt).inSeconds;

  /// Live values extrapolated from the fetch baseline so the sheet can
  /// tick every second without hammering the API.
  int get liveOnDutyS => onDutyNow ? cycleOnDutyS + _drift : cycleOnDutyS;

  int get liveRemainingS {
    final r = limitS - liveOnDutyS;
    return r > 0 ? r : 0;
  }

  int get liveRestElapsedS =>
      onDutyNow ? restElapsedS : restElapsedS + _drift;

  /// Driving ticks only while the app knows a ride is under way
  /// ([rideActive]); otherwise the server's value as fetched.
  int liveDrivingS({bool rideActive = false}) {
    final d = cycleDrivingS ?? 0;
    return rideActive && onDutyNow ? d + _drift : d;
  }

  int liveDrivingRemainingS({bool rideActive = false}) {
    final lim = drivingLimitS;
    if (lim == null) return 0;
    final r = lim - liveDrivingS(rideActive: rideActive);
    return r > 0 ? r : 0;
  }

  /// The 7-day total grows while on duty; off duty it is the server's value
  /// (older time leaving the window is picked up on the next fetch).
  int get liveWeeklyS {
    final w = weeklyOnDutyS ?? 0;
    return onDutyNow ? w + _drift : w;
  }

  int get liveWeeklyRemainingS {
    final lim = weeklyLimitS;
    if (lim == null) return 0;
    final r = lim - liveWeeklyS;
    return r > 0 ? r : 0;
  }

  /// The limit closest to running out: the server's [limitReason] when one
  /// blocks, else the smallest live remaining (on-duty first on a tie).
  /// Always [HosLimit.onDuty] on an older server.
  HosLimit bindingLimit({bool rideActive = false}) {
    final reason = limitReason;
    if (reason != null) return reason;
    var best = HosLimit.onDuty;
    var left = liveRemainingS;
    if (hasDriving) {
      final d = liveDrivingRemainingS(rideActive: rideActive);
      if (d < left) {
        best = HosLimit.driving;
        left = d;
      }
    }
    if (hasWeekly && liveWeeklyRemainingS < left) best = HosLimit.weekly;
    return best;
  }

  /// Live used / limit / remaining seconds of [limit].
  int usedS(HosLimit limit, {bool rideActive = false}) => switch (limit) {
    HosLimit.onDuty => liveOnDutyS,
    HosLimit.driving => liveDrivingS(rideActive: rideActive),
    HosLimit.weekly => liveWeeklyS,
  };

  int limitOf(HosLimit limit) => switch (limit) {
    HosLimit.onDuty => limitS,
    HosLimit.driving => drivingLimitS ?? limitS,
    HosLimit.weekly => weeklyLimitS ?? limitS,
  };

  int remainingOf(HosLimit limit, {bool rideActive = false}) =>
      switch (limit) {
        HosLimit.onDuty => liveRemainingS,
        HosLimit.driving => liveDrivingRemainingS(rideActive: rideActive),
        HosLimit.weekly => liveWeeklyRemainingS,
      };

  static int? _int(Object? v) => v is num ? v.toInt() : null;

  static HosLimit? _reason(Object? v) => switch (v) {
    'on_duty' => HosLimit.onDuty,
    'driving' => HosLimit.driving,
    'weekly' => HosLimit.weekly,
    _ => null,
  };

  factory HosStatus.fromJson(Map<String, dynamic> j) => HosStatus(
    onDutyNow: j['on_duty_now'] == true,
    cycleOnDutyS: (j['cycle_on_duty_s'] as num?)?.toInt() ?? 0,
    limitS: (j['limit_s'] as num?)?.toInt() ?? 14 * 3600,
    remainingS: (j['remaining_s'] as num?)?.toInt() ?? 14 * 3600,
    blockedFromNewRequests: j['blocked_from_new_requests'] == true,
    blockedFromOnline: j['blocked_from_online'] == true,
    restElapsedS: (j['rest_elapsed_s'] as num?)?.toInt() ?? 0,
    requiredRestS: (j['required_rest_s'] as num?)?.toInt() ?? 8 * 3600,
    canGoOnlineAt: j['can_go_online_at'] != null
        ? parseLostItemTime(j['can_go_online_at'])?.toLocal()
        : null,
    fetchedAt: DateTime.now(),
    cycleDrivingS: _int(j['cycle_driving_s']),
    // A zero/negative limit would divide by zero in the bars: ignore it.
    drivingLimitS: _positive(_int(j['driving_limit_s'])),
    drivingRemainingS: _int(j['driving_remaining_s']),
    weeklyOnDutyS: _int(j['weekly_on_duty_s']),
    weeklyLimitS: _positive(_int(j['weekly_limit_s'])),
    weeklyRemainingS: _int(j['weekly_remaining_s']),
    limitReason: _reason(j['limit_reason']),
  );

  static int? _positive(int? v) => v != null && v > 0 ? v : null;
}

/// Duty-clock API: status fetch plus the presence (duty session) calls.
/// Every method is failure-tolerant — HOS problems must never brick the
/// driving flow; server-side enforcement at ride-accept is the backstop.
class HosApi {
  HosApi._();

  static HosStatus? _cached;
  static const _ttl = Duration(seconds: 30);

  static String get _root => ApiConstants.baseUrl.replaceAll('/auth', '');

  static String? get _token {
    if (!Get.isRegistered<AuthController>()) return null;
    final t = Get.find<AuthController>().token.value;
    return t.isEmpty ? null : t;
  }

  /// Widget tests: answers [fetch] without a session or a request.
  @visibleForTesting
  static HosStatus? Function()? statusOverride;

  /// Null when the clock can't be read (offline, signed out, server error)
  /// — the sheet shows "unavailable". It used to return invented numbers
  /// (5 h on duty, 9 h left) in every failure case.
  static Future<HosStatus?> fetch({bool force = false}) async {
    final o = statusOverride;
    if (o != null) return o();
    final tok = _token;
    if (tok == null) return null;
    final c = _cached;
    if (!force && c != null && DateTime.now().difference(c.fetchedAt) < _ttl) {
      return c;
    }
    try {
      final res = await http
          .get(
            Uri.parse('$_root/drivers/hos'),
            headers: {'Authorization': 'Bearer $tok'},
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return _cached;
      _cached = HosStatus.fromJson(jsonDecode(res.body));
      return _cached;
    } catch (_) {
      return _cached;
    }
  }

  static Timer? _heartbeat;

  /// The shared position stream's latest fix (LocationController) — the
  /// source of `heading` / `speed_kmh`. A seam for tests.
  @visibleForTesting
  static Position? Function() latestFix = _streamFix;

  static Position? _streamFix() {
    try {
      if (Get.isRegistered<LocationController>()) {
        return Get.find<LocationController>().currentPosition;
      }
    } catch (_) {}
    return null;
  }

  /// `{lat, lng}` plus, when the latest fix has them, `heading` (only a real
  /// one, ≥ 0) and `speed_kmh` (Phase K Item 5: the matcher prefers drivers
  /// already heading toward a pickup). Old servers ignore the extra keys.
  static Map<String, Object> presenceBody(double lat, double lng,
          {Position? fix, DateTime? now}) =>
      {'lat': lat, 'lng': lng, ...PresenceMotion.fields(fix, now: now)};

  /// Idle-position heartbeat, POST /driver-rides/presence/heartbeat
  /// {lat,lng,heading?,speed_kmh?} every 8 s while online. The matcher ranks
  /// idle drivers by this stored position; without it a driver was offered
  /// rides against wherever they tapped Go Online for the whole shift.
  static void startHeartbeat(
    double? Function() currentLat,
    double? Function() currentLng,
  ) {
    stopHeartbeat();
    Future<void> tick() => heartbeatOnce(currentLat(), currentLng());

    tick();
    _heartbeat = Timer.periodic(const Duration(seconds: 8), (_) => tick());
  }

  /// Where a heartbeat answered `is_online: false` goes: the server took
  /// the driver offline (HOS limit, outside the jurisdiction, stale sweep).
  /// [ServerOfflineService] flips the app offline. Tests swap it.
  @visibleForTesting
  static Future<void> Function(Map<String, dynamic> body) onServerOffline =
      (body) => ServerOfflineService.I.onHeartbeatOffline(body);

  /// One heartbeat POST. A 2xx answer with `is_online: false` means the
  /// server dropped the ping because this driver is offline there.
  @visibleForTesting
  static Future<void> heartbeatOnce(double? lat, double? lng) async {
    final tok = _token;
    if (tok == null || lat == null || lng == null) return;
    http.Response res;
    try {
      res = await http
          .post(
            Uri.parse(presenceHeartbeatUrl),
            headers: {
              'Authorization': 'Bearer $tok',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(presenceBody(lat, lng, fix: latestFix())),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return;
    }
    if (res.statusCode < 200 || res.statusCode >= 300) return;
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {}
    // Only an explicit false: an older server sends no is_online at all.
    if (body == null || body['is_online'] != false) return;
    try {
      await onServerOffline(body);
    } catch (_) {}
  }

  static void stopHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = null;
  }

  /// Sign-out: stop the heartbeat and forget the cached clock so the next
  /// driver on this phone never sees (or posts for) the previous one.
  static void resetSession() {
    stopHeartbeat();
    _cached = null;
    // A take-offline notice held during the last driver's ride is theirs.
    ServerOfflineService.I.reset();
  }

  static String get presenceHeartbeatUrl =>
      '$_root/driver-rides/presence/heartbeat';

  /// Opens the duty session server-side (starts/continues the 14 h clock).
  /// Returns null on success, or the human message when HOS refuses.
  /// [goOnline] has the code too (for the vehicle-gate actions).
  static Future<String?> startDuty(double? lat, double? lng) async =>
      (await goOnline(lat, lng))?.message;

  /// POST /driver-rides/presence/online. Null on success, else why not:
  /// HOS rest, the go-online gate (decision 3: approved, active,
  /// console-categorized primary vehicle of a class the market offers —
  /// `detail {code, message}`), or a failure. Refuses locally (and says so)
  /// without a GPS fix: the position sent here is the matcher's first
  /// candidate point, and (0,0) put the driver in the Gulf of Guinea.
  static Future<GoOnlineRefusal?> goOnline(double? lat, double? lng) async {
    final tok = _token;
    if (tok == null) return null;
    if (lat == null || lng == null) {
      return const GoOnlineRefusal(
          'Waiting for your location — turn on GPS and try again.');
    }
    try {
      final res = await http
          .post(
            Uri.parse('$_root/driver-rides/presence/online'),
            headers: {
              'Authorization': 'Bearer $tok',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(presenceBody(lat, lng, fix: latestFix())),
          )
          .timeout(const Duration(seconds: 10));
      _cached = null; // duty state just changed
      if (res.statusCode == 403) {
        return GoOnlineRefusal.forbidden(
          res.body,
          formatTime: (at) {
            final t = parseLostItemTime(at)?.toLocal();
            return t == null ? null : _hhmm(t);
          },
          formatDayTime: (at) {
            final t = parseLostItemTime(at)?.toLocal();
            return t == null ? null : when(t);
          },
        );
      }
      if (res.statusCode >= 200 && res.statusCode < 300) return null;
      // K3: two go-online taps raced on one photo check; the second is
      // simply told to try again.
      if (res.statusCode == 409 &&
          res.body.contains(GoOnlineRefusal.photoVerificationBusy)) {
        return const GoOnlineRefusal(
          'Just a moment — please try again.',
          code: GoOnlineRefusal.photoVerificationBusy,
        );
      }
      // Any other unexpected status (500, 502, etc.) is a real failure —
      // don't silently let the driver go online when the backend never
      // recorded the duty session.
      return const GoOnlineRefusal(
          "Couldn't reach the server — please try again.");
    } catch (_) {
      // Genuine network failure — no longer silently treated as success.
      return const GoOnlineRefusal(
          "Couldn't reach the server — check your connection and try again.");
    }
  }

  /// Closes the duty session — the 8 h rest countdown starts now. Returns
  /// true only on a confirmed success so the caller can tell a dropped
  /// request apart from an actual one.
  static Future<bool> endDuty() async {
    stopHeartbeat();
    final tok = _token;
    if (tok == null) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$_root/driver-rides/presence/offline'),
            headers: {'Authorization': 'Bearer $tok'},
          )
          .timeout(const Duration(seconds: 10));
      _cached = null;
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// "HH:MM" today, "tomorrow HH:MM", else "Fri HH:MM": the 7-day limit can
  /// lift days away, where a bare time would read as today.
  static String when(DateTime t, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final day = DateTime(t.year, t.month, t.day);
    final days = day.difference(today).inDays;
    if (days <= 0) return _hhmm(t);
    if (days == 1) return 'tomorrow ${_hhmm(t)}';
    return '${_weekdays[t.weekday - 1]} ${_hhmm(t)}';
  }

  /// "5h 07m" for the limit bars.
  static String fmtShort(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    return '${s ~/ 3600}h ${((s % 3600) ~/ 60).toString().padLeft(2, '0')}m';
  }

  /// "14 h", or "13.5 h" for a limit that isn't whole hours.
  static String hoursLabel(int seconds) {
    if (seconds % 3600 == 0) return '${seconds ~/ 3600} h';
    return '${(seconds / 3600).toStringAsFixed(1)} h';
  }

  static String fmt(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    final h = s ~/ 3600, m = (s % 3600) ~/ 60;
    return '${h}hrs ${m.toString().padLeft(2, '0')} Mins';
  }
}
