import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:geolocator/geolocator.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/map/mapbox_config.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/services/nav_guidance.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/route_congestion.dart';

// Phase K Item 5 — Smart Routing & U-Turn Avoidance (driver app half).
// Backend contract: driver_passenger_api docs/HEADING_MATCHING.md.

/// `heading` / `speed_kmh` for the presence heartbeat and go-online.
class PresenceMotion {
  PresenceMotion._();

  /// A fix older than this says nothing about where the car points now.
  static const Duration maxAge = Duration(seconds: 30);

  /// The optional motion fields of a presence ping, from the shared
  /// stream's latest fix. `heading` only when the phone has a real one
  /// (Geolocator reports -1 without), `speed_kmh` = m/s × 3.6. Empty when
  /// there is no fix, or it is stale.
  static Map<String, double> fields(Position? fix, {DateTime? now}) {
    if (fix == null) return const {};
    final age = (now ?? DateTime.now()).difference(fix.timestamp);
    if (age.abs() > maxAge) return const {};
    final out = <String, double>{};
    final h = fix.heading;
    if (h.isFinite && h >= 0 && h <= 360) {
      out['heading'] = (h * 10).round() / 10;
    }
    final s = fix.speed;
    if (s.isFinite && s >= 0) {
      out['speed_kmh'] = (math.min(s * 3.6, 300.0) * 10).round() / 10;
    }
    return out;
  }
}

/// The car's direction of travel for the route request, when it means
/// something. Below walking-pace speeds a phone's heading is noise.
class RoutingHeading {
  RoutingHeading._();

  /// Same floor as the matcher's default `heading_min_speed_kmh`.
  static const double minSpeedKmh = 8;
  static const Duration latestMaxAge = Duration(seconds: 20);

  /// Stopped at a light: the heading from the last moving fix still holds
  /// for a while, as long as the car has not moved off since.
  static const Duration movingMaxAge = Duration(seconds: 90);
  static const double movingMaxDriftM = 40;

  static bool isMoving(Position p) =>
      p.heading.isFinite &&
      p.heading >= 0 &&
      p.speed.isFinite &&
      p.speed * 3.6 >= minSpeedKmh;

  static double? pick(Position? latest, Position? lastMoving,
      {DateTime? now}) {
    final t = now ?? DateTime.now();
    if (latest != null &&
        isMoving(latest) &&
        t.difference(latest.timestamp).abs() <= latestMaxAge) {
      return latest.heading % 360;
    }
    if (lastMoving == null || !isMoving(lastMoving)) return null;
    if (t.difference(lastMoving.timestamp).abs() > movingMaxAge) return null;
    if (latest != null &&
        Geolocator.distanceBetween(latest.latitude, latest.longitude,
                lastMoving.latitude, lastMoving.longitude) >
            movingMaxDriftM) {
      return null;
    }
    return lastMoving.heading % 360;
  }
}

/// The OSRM route request (the app's Maps key has Directions disabled, so
/// navigation runs on OSRM — see TrackingService._drawTrackingRoute).
class OsrmRouteQuery {
  OsrmRouteQuery._();

  /// `<routing_base_url>/route/v1/driving/`: the server-configured OSRM
  /// (GET /config/client-flags), else the compiled public server.
  static String get base => ClientConfigService.I.osrmDrivingPrefix;

  /// ± degrees around the phone's heading the start segment may point.
  static const int bearingTolerance = 60;

  /// With a heading, the start is snapped within this many metres; a
  /// failure (NoSegment) falls back to the plain request.
  static const int originRadiusM = 50;

  static String _c(LatLng p) =>
      '${p.longitude.toStringAsFixed(6)},${p.latitude.toStringAsFixed(6)}';

  /// Every request (preview, place navigation, the plain retry too) asks
  /// for `approaches=curb` at every stop: arrive with the pickup (or stop,
  /// or drop-off) on the passenger's side of the street. [smart] adds the
  /// U-turn-aware options:
  /// - `bearings` (only with a [heading]): leave in the direction the car is
  ///   already going, so the route never starts with a hidden U-turn;
  /// - `continue_straight=true`: no U-turn at an intermediate stop;
  /// - `alternatives=true` (OSRM only does this for two coordinates): one
  ///   request returns the fastest route and its alternatives.
  ///
  /// [destinationRadiusM] / [relaxDestination] are the one re-request made
  /// when a route ends far short of its target (RouteEndGap): the last point
  /// must snap to a road within that many metres, from either side.
  static Uri build({
    required LatLng origin,
    List<LatLng> waypoints = const [],
    required LatLng destination,
    double? heading,
    bool smart = true,
    int? destinationRadiusM,
    bool relaxDestination = false,
  }) {
    final coords = [origin, ...waypoints, destination];
    final params = <String>[
      'overview=full',
      'geometries=geojson',
      'steps=true',
      approaches(coords.length, relaxLast: relaxDestination),
    ];
    final withHeading = smart && heading != null && heading.isFinite;
    if (smart) {
      if (coords.length == 2) params.add('alternatives=true');
      params.add('continue_straight=true');
      if (withHeading) {
        final b = heading.round() % 360;
        params.add('bearings=$b,$bearingTolerance${';' * (coords.length - 1)}');
      }
    }
    final radii = radiuses(
      coords.length,
      withHeading: withHeading,
      destinationRadiusM: destinationRadiusM,
    );
    if (radii != null) params.add(radii);
    return Uri.parse('$base${coords.map(_c).join(';')}?${params.join('&')}');
  }

  /// `approaches=` for [n] coordinates: the start anywhere, every stop at
  /// the curb ([relaxLast]: the last one from either side).
  static String approaches(int n, {bool relaxLast = false}) =>
      'approaches=${['unrestricted', for (var i = 1; i < n; i++) (relaxLast && i == n - 1) ? 'unrestricted' : 'curb'].join(';')}';

  /// `radiuses=` for [n] coordinates, or null when every one is unlimited
  /// (the server's default): [originRadiusM] for the start when routing
  /// [withHeading], [destinationRadiusM] for the last point when given.
  static String? radiuses(
    int n, {
    required bool withHeading,
    int? destinationRadiusM,
  }) {
    if (!withHeading && destinationRadiusM == null) return null;
    return 'radiuses=${[
      withHeading ? '$originRadiusM' : 'unlimited',
      for (var i = 1; i < n; i++) (destinationRadiusM != null && i == n - 1) ? '$destinationRadiusM' : 'unlimited',
    ].join(';')}';
  }

  /// True when the server understood the request but could not honour the
  /// smart options (e.g. no road within [originRadiusM] in the car's
  /// direction): worth one plain retry. An outage or a 429 is not.
  static bool shouldRetryPlain(int status, Object? body) {
    if (status == 400) return true;
    if (status != 200) return false;
    final code = body is Map ? body['code'] : null;
    return code is String && code != 'Ok';
  }
}

/// The Mapbox Directions v5 request — same shape and U-turn-aware options as
/// [OsrmRouteQuery.build] (Mapbox's Directions API takes the same
/// `bearings`/`approaches`/`continue_straight`/`alternatives` params, and its
/// response is OSRM-compatible, so [RouteOptions.fromOsrm] parses it
/// unchanged). Tried first by RoadRoutes: Mapbox's
/// road network covers markets our own OSRM deployment may not have data
/// for, the same token the passenger app already uses for its own
/// Directions calls (MapboxConfig — "Rotate it here (and in the passenger
/// app)").
class MapboxRouteQuery {
  MapboxRouteQuery._();

  static const _host = 'api.mapbox.com';

  static String _c(LatLng p) =>
      '${p.longitude.toStringAsFixed(6)},${p.latitude.toStringAsFixed(6)}';

  /// Null without a token (never sent: Uri.https would just 401).
  static Uri? build({
    required LatLng origin,
    List<LatLng> waypoints = const [],
    required LatLng destination,
    double? heading,
    bool smart = true,
    int? destinationRadiusM,
    bool relaxDestination = false,
  }) {
    final token = MapboxConfig.accessToken;
    if (token.isEmpty) return null;
    final coords = [origin, ...waypoints, destination];
    // Traffic-aware for a short stop list, same threshold the passenger
    // app's mapbox_service.dart uses; a longer one needs the plain profile.
    final profile = coords.length <= 3 ? 'driving-traffic' : 'driving';
    final params = <String>[
      'overview=full',
      'geometries=geojson', // full precision, never polyline (precision 5)
      'steps=true',
      OsrmRouteQuery.approaches(coords.length, relaxLast: relaxDestination),
      // Live congestion per segment of the line (traffic profile only).
      if (profile == 'driving-traffic') 'annotations=congestion',
    ];
    final withHeading = smart && heading != null && heading.isFinite;
    if (smart) {
      if (coords.length == 2) params.add('alternatives=true');
      params.add('continue_straight=true');
      if (withHeading) {
        final b = heading.round() % 360;
        params.add(
            'bearings=$b,${OsrmRouteQuery.bearingTolerance}${';' * (coords.length - 1)}');
      }
    }
    final radii = OsrmRouteQuery.radiuses(
      coords.length,
      withHeading: withHeading,
      destinationRadiusM: destinationRadiusM,
    );
    if (radii != null) params.add(radii);
    params.add('access_token=$token');
    return Uri.parse(
        'https://$_host/directions/v5/mapbox/$profile/${coords.map(_c).join(';')}?${params.join('&')}');
  }
}

enum RouteOption { fastest, avoidUturn }

extension RouteOptionWire on RouteOption {
  String get wire => this == RouteOption.fastest ? 'fastest' : 'avoid_uturn';
}

/// One OSRM route.
class RouteAlternative {
  RouteAlternative(this.route, {this.source = RouteSource.osrm})
      : durationS = (route['duration'] as num?)?.toDouble() ?? 0,
        distanceM = (route['distance'] as num?)?.toDouble() ?? 0,
        hasUturn = routeHasUturn(route);

  final Map route;
  final double durationS;
  final double distanceM;
  final bool hasUturn;

  /// The server that drew it.
  final RouteSource source;

  /// Mapbox's congestion per segment of [points], or null (OSRM, a plain
  /// profile, or a count that does not fit the line).
  late final List<String>? congestion =
      RouteCongestion.parse(route, points.length);

  /// Any U-turn manoeuvre on the way (NavGuidance's step parsing). The
  /// arrival's side and the departure are not manoeuvres.
  static bool routeHasUturn(Map route) => NavGuidance.parseOsrm(route).any(
      (s) => s.modifier == 'uturn' && s.type != 'arrive' && s.type != 'depart');

  List<LatLng> get points {
    final g = route['geometry'];
    final coords = g is Map && g['coordinates'] is List
        ? g['coordinates'] as List
        : const <dynamic>[];
    final out = <LatLng>[];
    for (final c in coords) {
      if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
        out.add(LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()));
      }
    }
    return out;
  }
}

/// What one OSRM answer offers: the fastest route and, when that one needs
/// a U-turn, the quickest alternative that does not.
class RouteOptions {
  RouteOptions._(this.fastest, this.avoid, this.snapped);

  /// Past this many extra minutes the detour is not offered.
  static const double maxExtraMinutes = 10;

  final RouteAlternative fastest;
  final RouteAlternative? avoid;

  /// OSRM's snapped location of each coordinate (null where missing).
  final List<LatLng?> snapped;

  /// Null when the answer has no usable route, or (with [maxSnapM]) moved a
  /// point further than that to reach a road: it is off that server's map.
  static RouteOptions? fromOsrm(
    Object? data, {
    double? maxSnapM,
    RouteSource source = RouteSource.osrm,
  }) {
    if (data is! Map || data['routes'] is! List) return null;
    if (maxSnapM != null && data['waypoints'] is List) {
      for (final w in data['waypoints'] as List) {
        final d = w is Map ? w['distance'] : null;
        if (d is num && d > maxSnapM) return null;
      }
    }
    final alts = <RouteAlternative>[
      for (final r in data['routes'] as List)
        if (r is Map) RouteAlternative(r, source: source),
    ].where((a) => a.points.length >= 2).toList();
    if (alts.isEmpty) return null;
    final fastest = alts.reduce((a, b) => b.durationS < a.durationS ? b : a);
    RouteAlternative? avoid;
    if (fastest.hasUturn) {
      for (final a in alts) {
        if (a.hasUturn) continue;
        if (avoid == null || a.durationS < avoid.durationS) avoid = a;
      }
    }
    final snapped = <LatLng?>[];
    final wps = data['waypoints'];
    if (wps is List) {
      for (final w in wps) {
        final loc = w is Map ? w['location'] : null;
        snapped.add(loc is List &&
                loc.length >= 2 &&
                loc[0] is num &&
                loc[1] is num
            ? LatLng((loc[1] as num).toDouble(), (loc[0] as num).toDouble())
            : null);
      }
    }
    return RouteOptions._(fastest, avoid, snapped);
  }

  bool get uturnRequired => fastest.hasUturn;

  /// Avoid-U-turn minus fastest, minutes (null without an alternative).
  double? get extraMinutes {
    final a = avoid;
    return a == null ? null : (a.durationS - fastest.durationS) / 60;
  }

  /// The two-option preview is worth showing: the fastest route needs a
  /// U-turn and a reasonable one without exists.
  bool get offerChoice {
    final x = extraMinutes;
    return uturnRequired && x != null && x <= maxExtraMinutes;
  }

  RouteAlternative routeFor(RouteOption o) =>
      (o == RouteOption.avoidUturn && offerChoice) ? avoid! : fastest;

  /// "+3 min" (never "+0 min").
  String get extraLabel {
    final x = extraMinutes ?? 0;
    final n = x.round();
    return n < 1 ? '+<1 min' : '+$n min';
  }

  /// The snapped location of the last coordinate (the leg's target).
  LatLng? get snappedTarget => snapped.isEmpty ? null : snapped.last;
}

/// The driver's route choice, remembered for this app session only
/// (in memory: an app restart forgets it; sign-out calls [reset]).
class RouteChoiceMemory {
  RouteChoiceMemory._();
  static RouteOption? last;
  static void remember(RouteOption o) => last = o;
  static void reset() => last = null;
}

enum PromptAction { none, open, refresh, close }

class RouteDecision {
  const RouteDecision(this.option, this.prompt);
  final RouteOption option;
  final PromptAction prompt;
}

/// Which route to draw and what to do with the two-option preview.
///
/// - The preview opens only on a NEW leg whose fastest route needs a U-turn
///   (and a reasonable alternative exists); its default is the driver's last
///   choice this session, else Fastest.
/// - A redraw of the same leg (GPS refine, reroute, retry) never asks again:
///   it keeps the open preview's selection, or the leg's choice.
/// - No U-turn on the fastest route: no preview, the fastest route.
class RouteChoicePlanner {
  RouteChoicePlanner._();

  static RouteDecision decide({
    required RouteOptions options,
    required bool newLeg,
    required bool promptOpen,
    RouteOption? promptSelected,
    RouteOption? legChoice,
    RouteOption? remembered,
  }) {
    if (!options.offerChoice) {
      return RouteDecision(RouteOption.fastest,
          promptOpen ? PromptAction.close : PromptAction.none);
    }
    if (newLeg) {
      return RouteDecision(remembered ?? RouteOption.fastest, PromptAction.open);
    }
    if (promptOpen) {
      return RouteDecision(promptSelected ?? remembered ?? RouteOption.fastest,
          PromptAction.refresh);
    }
    return RouteDecision(
        legChoice ?? remembered ?? RouteOption.fastest, PromptAction.none);
  }
}

/// The two-option preview on screen.
class RouteChoicePrompt {
  const RouteChoicePrompt({
    required this.legKey,
    required this.options,
    required this.selected,
  });
  final String legKey;
  final RouteOptions options;
  final RouteOption selected;

  RouteChoicePrompt copyWith({RouteOptions? options, RouteOption? selected}) =>
      RouteChoicePrompt(
        legKey: legKey,
        options: options ?? this.options,
        selected: selected ?? this.selected,
      );

  static const String fastestTitle = 'Fastest · U-turn required';
  String get avoidTitle => 'Avoid U-turn · ${options.extraLabel}';
}

enum RouteOptionPostResult { recorded, ignored, unsupported, skipped }

typedef RouteOptionPoster = Future<http.Response> Function(Uri url,
    {Object? body});

/// POST /driver-rides/{ride_id}/route-option — one event per choice,
/// best-effort. The body is enums and a number only (no coordinates, no
/// heading); the debug line carries the ride id and the option, nothing
/// else. A 409 (the trip moved on) needs nothing; an older server that has
/// no such route (404/405) stops the posting for the rest of the session.
class RouteOptionLog {
  RouteOptionLog._();

  static bool _unsupported = false;
  static bool get unsupported => _unsupported;

  @visibleForTesting
  static RouteOptionPoster? poster;

  static void resetSession() => _unsupported = false;

  static Map<String, Object> body(
          RouteOption option, bool uturnRequired, double extraMinutes) =>
      {
        'option': option.wire,
        'uturn_required': uturnRequired,
        'extra_minutes': (extraMinutes.clamp(-60.0, 180.0) * 10).round() / 10,
      };

  static Future<RouteOptionPostResult> post(
    String rideId, {
    required RouteOption option,
    required bool uturnRequired,
    required double extraMinutes,
  }) async {
    if (_unsupported || rideId.isEmpty || !extraMinutes.isFinite) {
      return RouteOptionPostResult.skipped;
    }
    try {
      final send = poster ??
          (Uri u, {Object? body}) => authedPost(u,
              body: body, timeout: const Duration(seconds: 10));
      final res = await send(
        Uri.parse(ApiConstants.driverRouteOptionEndpoint(rideId)),
        body: jsonEncode(body(option, uturnRequired, extraMinutes)),
      );
      debugPrint('[RouteOption] ride=$rideId option=${option.wire} '
          'status=${res.statusCode}');
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return RouteOptionPostResult.recorded;
      }
      if (res.statusCode == 405 ||
          (res.statusCode == 404 && !_isRideNotFound(res.body))) {
        _unsupported = true;
        return RouteOptionPostResult.unsupported;
      }
      return RouteOptionPostResult.ignored;
    } catch (_) {
      return RouteOptionPostResult.ignored;
    }
  }

  /// The endpoint exists but the ride is unknown — not an old server.
  static bool _isRideNotFound(String body) {
    try {
      final b = jsonDecode(body);
      return b is Map && b['detail'] == 'Ride not found';
    } catch (_) {
      return false;
    }
  }
}
