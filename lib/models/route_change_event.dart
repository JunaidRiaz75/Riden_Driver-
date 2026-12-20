import 'package:flutter/foundation.dart';

/// What the rider changed on the route.
enum RouteChangeKind {
  stopAdded,
  stopRemoved,
  destinationChanged,

  /// A change the payload didn't name (a newer kind, or a catch-up re-read).
  other;

  /// The banner's headline.
  String get headline => switch (this) {
    RouteChangeKind.stopAdded => 'Rider added a stop',
    RouteChangeKind.stopRemoved => 'Rider removed a stop',
    RouteChangeKind.destinationChanged => 'New destination',
    RouteChangeKind.other => 'Route updated',
  };

  /// `change_type` / push `kind`, or the `destination_changed` alias event.
  static RouteChangeKind of(Map<String, dynamic> payload) {
    final raw = _s(payload['change_type']).isNotEmpty
        ? _s(payload['change_type'])
        : _s(payload['kind']);
    switch (raw) {
      case 'stop_added':
        return RouteChangeKind.stopAdded;
      case 'stop_removed':
        return RouteChangeKind.stopRemoved;
      case 'destination_changed':
        return RouteChangeKind.destinationChanged;
    }
    if (_s(payload['event']) == 'destination_changed' ||
        _s(payload['type']) == 'destination_changed') {
      return RouteChangeKind.destinationChanged;
    }
    return RouteChangeKind.other;
  }
}

/// The prominent in-ride banner for one route change.
@immutable
class RouteChangeAnnouncement {
  const RouteChangeAnnouncement({
    required this.rideId,
    required this.kind,
    required this.detail,
    required this.at,
  });

  final String rideId;
  final RouteChangeKind kind;

  /// One calm line under the headline (the new place, and the driver's
  /// new net estimate when the frame carries one).
  final String detail;
  final DateTime at;

  String get headline => kind.headline;
}

/// Where a route change was heard from.
enum RouteChangeSource {
  /// `ride_route_updated` / `destination_changed` on the driver socket.
  frame,

  /// The `ride_route_updated` FCM push.
  push,

  /// The ride poll noticed `route_change_count` went up (the socket was down,
  /// e.g. while the app was in the background).
  poll,
}

enum RouteChangeDecision {
  /// Already handled: do nothing.
  drop,

  /// Re-read the ride and redraw, but don't announce it again.
  refreshOnly,

  /// Re-read, redraw and show the banner.
  announce,
}

/// Turns the several signals for one route change into one banner.
///
/// The API announces a change on the socket as `ride_route_updated` (once to
/// the driver, and older servers again via the ride broadcast) and, for a
/// destination change, as the alias `destination_changed`; it also pushes
/// it over FCM. Frames are keyed by ride + the change's version
/// (`route_change_count`, the length of `route_changes`, or the last change's
/// timestamp) when the frame carries one, else by its content. A push or a
/// poll catch-up carries no version, so it only announces when no other
/// signal announced a change for that ride in the last [crossWindow].
class RouteChangeGate {
  RouteChangeGate({
    DateTime Function()? now,
    this.versionWindow = const Duration(minutes: 10),
    this.contentWindow = const Duration(seconds: 15),
    this.crossWindow = const Duration(seconds: 30),
  }) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Duration versionWindow;
  final Duration contentWindow;
  final Duration crossWindow;

  final Map<String, DateTime> _frames = {};
  final Map<String, DateTime> _announced = {};

  RouteChangeDecision decide(
    Map<String, dynamic> payload,
    RouteChangeSource source,
  ) {
    final now = _now();
    _frames.removeWhere(
      (k, at) =>
          now.difference(at) >
          (k.startsWith('v|') ? versionWindow : contentWindow),
    );
    _announced.removeWhere((_, at) => now.difference(at) > crossWindow);
    final ride = _s(payload['ride_id']);
    if (ride.isEmpty) return RouteChangeDecision.drop;

    if (source == RouteChangeSource.frame) {
      final key = frameKey(payload);
      if (_frames.containsKey(key)) return RouteChangeDecision.drop;
      _frames[key] = now;
    }
    if (_announced.containsKey(ride)) {
      // Someone already told the driver about a change on this ride a
      // moment ago. A frame with a new version is a NEW change; anything
      // else is the same change heard twice.
      final newVersion =
          source == RouteChangeSource.frame &&
          frameKey(payload).startsWith('v|');
      if (!newVersion) return RouteChangeDecision.refreshOnly;
    }
    _announced[ride] = now;
    return RouteChangeDecision.announce;
  }

  /// Identical for the copies of one change on the socket.
  @visibleForTesting
  static String frameKey(Map<String, dynamic> p) {
    final ride = _s(p['ride_id']);
    final version = _version(p);
    if (version != null) return 'v|$ride|$version';
    final kind = RouteChangeKind.of(p).name;
    final total = _n(p['driver_earning_estimate']);
    final dest = p['new_destination'];
    final lat = _n(p['dropoff_lat']) ?? (dest is Map ? _n(dest['lat']) : null);
    final lng = _n(p['dropoff_lng']) ?? (dest is Map ? _n(dest['lng']) : null);
    final stops = p['stops'] is List ? (p['stops'] as List).length : -1;
    return 'c|$ride|$kind|${total?.toStringAsFixed(2)}|'
        '${lat?.toStringAsFixed(5)},${lng?.toStringAsFixed(5)}|$stops';
  }

  static String? _version(Map<String, dynamic> p) {
    final count = p['route_change_count'];
    if (count is num) return 'n${count.toInt()}';
    final changes = p['route_changes'];
    if (changes is List && changes.isNotEmpty) return 'n${changes.length}';
    final last = p['route_change'];
    if (last is Map && _s(last['at']).isNotEmpty) return 't${_s(last['at'])}';
    final at = _s(p['changed_at']).isNotEmpty
        ? _s(p['changed_at'])
        : _s(p['at']);
    if (at.isNotEmpty) return 't$at';
    return null;
  }
}

String _s(Object? v) => v?.toString().trim() ?? '';

double? _n(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}
