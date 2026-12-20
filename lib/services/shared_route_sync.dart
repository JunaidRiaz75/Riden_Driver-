import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/route_congestion.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/polyline_codec.dart';

/// The live leg a shared route belongs to.
enum SharedRouteLeg { toPickup, toDropoff }

extension SharedRouteLegWire on SharedRouteLeg {
  String get wire =>
      this == SharedRouteLeg.toPickup ? 'to_pickup' : 'to_dropoff';
}

enum SharedRoutePostResult { sent, deferred, skipped }

typedef SharedRoutePoster =
    Future<http.Response> Function(Uri url, {Object? body});
typedef SharedRouteTimerFactory =
    Timer Function(Duration delay, void Function() callback);

/// One shared route: the rider draws exactly the line the driver drives.
///
/// After the driver app draws a NEW route for a live leg (first draw,
/// reroute, leg change, a route option picked) it posts that line —
/// `POST /driver-rides/{ride_id}/route` — when the server's client flag
/// `shared_route_enabled` is on. At most once per [minInterval] per leg: a
/// newer route inside that window replaces the waiting one and goes when
/// the window ends; a different leg (or destination / stops) goes at once.
/// Fire-and-forget: the drawing never waits on it, failures are only
/// logged (status code only — never the line or the URL), and a 404 (an
/// older server) stops posting for that ride.
class SharedRouteSync {
  SharedRouteSync({
    this.minInterval = const Duration(seconds: 10),
    DateTime Function()? clock,
    SharedRouteTimerFactory? timer,
    this.poster,
    this.enabled,
  }) : _clock = clock ?? DateTime.now,
       _timer = timer ?? Timer.new;

  static SharedRouteSync I = SharedRouteSync();

  /// Contract limits (the server answers 422 past them).
  static const int maxPolylineChars = 200000;
  static const int maxCongestionItems = 10000;

  final Duration minInterval;
  final DateTime Function() _clock;
  final SharedRouteTimerFactory _timer;

  /// Tests swap the request and the flag.
  @visibleForTesting
  SharedRoutePoster? poster;
  @visibleForTesting
  bool Function()? enabled;

  bool get _on =>
      (enabled ?? () => ClientConfigService.I.lastGood?.sharedRoute == true)();

  final Set<String> _stopped = {};
  String? _lastRide;
  SharedRouteLeg? _lastLeg;
  String? _lastKey;
  DateTime? _lastAt;
  Timer? _waiting;
  ({String rideId, Map<String, Object?> body})? _pending;

  /// The contract body, or null when the line cannot be sent (fewer than two
  /// points, or longer than [maxPolylineChars]). Congestion that does not fit
  /// the line or the limit goes as null.
  static Map<String, Object?>? body({
    required SharedRouteLeg leg,
    required List<LatLng> points,
    required double distanceM,
    required double durationS,
    required List<String>? congestion,
    required RouteSource source,
  }) {
    if (points.length < 2) return null;
    final line = PolylineCodec.encode(points, precision: 6);
    if (line.length > maxPolylineChars) return null;
    final c =
        (congestion != null &&
            congestion.length == points.length - 1 &&
            congestion.length <= maxCongestionItems)
        ? congestion
        : null;
    double nonNeg(double v) => v.isFinite && v > 0 ? v : 0;
    return {
      'leg': leg.wire,
      'polyline6': line,
      'distance_m': nonNeg(distanceM),
      'duration_s': nonNeg(durationS),
      'congestion': c,
      'source': source.wire,
    };
  }

  /// A new route for [leg] of [rideId] is on the map. [routeKey] tells a
  /// redraw of the same leg (reroute) from a new destination or stops.
  SharedRoutePostResult routeDrawn({
    required String rideId,
    required SharedRouteLeg leg,
    required String routeKey,
    required List<LatLng> points,
    required double distanceM,
    required double durationS,
    required List<String>? congestion,
    required RouteSource source,
  }) {
    if (rideId.isEmpty || _stopped.contains(rideId) || !_on) {
      return SharedRoutePostResult.skipped;
    }
    final b = body(
      leg: leg,
      points: points,
      distanceM: distanceM,
      durationS: durationS,
      congestion: congestion,
      source: source,
    );
    if (b == null) return SharedRoutePostResult.skipped;
    final now = _clock();
    final last = _lastAt;
    final sameLeg =
        rideId == _lastRide && leg == _lastLeg && routeKey == _lastKey;
    if (sameLeg && last != null && now.difference(last) < minInterval) {
      _pending = (rideId: rideId, body: b);
      _waiting ??= _timer(minInterval - now.difference(last), _flush);
      return SharedRoutePostResult.deferred;
    }
    cancelPending();
    _lastRide = rideId;
    _lastLeg = leg;
    _lastKey = routeKey;
    _lastAt = now;
    unawaited(_send(rideId, b));
    return SharedRoutePostResult.sent;
  }

  void _flush() {
    _waiting = null;
    final p = _pending;
    _pending = null;
    if (p == null || _stopped.contains(p.rideId) || !_on) return;
    _lastAt = _clock();
    unawaited(_send(p.rideId, p.body));
  }

  /// The ride ended or tracking stopped: a waiting route is not sent.
  void cancelPending() {
    _waiting?.cancel();
    _waiting = null;
    _pending = null;
  }

  Future<void> _send(String rideId, Map<String, Object?> b) async {
    try {
      final send =
          poster ??
          (Uri u, {Object? body}) =>
              authedPost(u, body: body, timeout: const Duration(seconds: 10));
      final res = await send(
        Uri.parse(ApiConstants.driverRideRouteEndpoint(rideId)),
        body: jsonEncode(b),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) return;
      if (res.statusCode == 404) {
        // An older server (or a ride it no longer knows): stop for this ride.
        _stopped.add(rideId);
        if (_pending?.rideId == rideId) cancelPending();
      }
      debugPrint(
        '[SharedRoute] ride=$rideId leg=${b['leg']} '
        'status=${res.statusCode}',
      );
    } catch (e) {
      debugPrint('[SharedRoute] post failed (${e.runtimeType})');
    }
  }

  @visibleForTesting
  bool stoppedFor(String rideId) => _stopped.contains(rideId);
}
