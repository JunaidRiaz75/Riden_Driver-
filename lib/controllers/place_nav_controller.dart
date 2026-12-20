import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/map/map_types.dart';

import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/road_routes.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/route_end_gap.dart';
import 'package:riden_driver_app/services/route_follower.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/utils/route_gradient.dart';

/// Where the driver chose to go from the demand map (a searched place, a
/// demand zone, or a dropped pin). Not a ride — nobody is waiting there.
class PlaceNavTarget {
  const PlaceNavTarget({
    required this.name,
    required this.lat,
    required this.lng,
    this.subtitle,
  });

  final String name;
  final String? subtitle;
  final double lat;
  final double lng;

  LatLng get point => LatLng(lat, lng);
}

/// A driving route: geometry plus the distance / duration for all of it.
class PlaceRoute {
  const PlaceRoute({
    required this.points,
    required this.distanceM,
    required this.durationS,
  });

  final List<LatLng> points;
  final double distanceM;
  final double durationS;
}

typedef PlaceRouteFetcher =
    Future<PlaceRoute?> Function(LatLng from, LatLng to);

enum PlaceNavStart { started, blockedByRide, noLocation }

enum PlaceNavEnd { user, arrived, rideAccepted, signedOut }

/// What place navigation draws on the shared home map. Split out so the
/// state machine is testable without a GoogleMap.
abstract class PlaceNavMap {
  /// Navigation began: follow the car, heading-up.
  void begin();

  /// Draw [route] (may be empty while it loads / when routing failed) and the
  /// destination flag.
  void show(List<LatLng> route, LatLng destination);

  /// The whole road route (empty: none): the car is drawn locked onto it.
  void carRoute(List<LatLng> route);

  /// Remove what [show] drew. [restoreCamera] flattens the camera back to
  /// north-up following; off while a ride took the map over.
  void clear({required bool restoreCamera, required bool keepMarker});
}

/// In-app navigation to a place the driver picked on the demand map, while
/// they have no ride: route line, follow camera, distance / ETA remaining,
/// "End navigation", and "You've arrived" within [arriveRadiusM].
///
/// It never touches the driver's online state, presence or the offer flow.
/// An incoming offer takes the map over exactly as before (navigation keeps
/// its target but stops drawing — [paused]); declining it gives the map back
/// on the next tick; accepting it ends navigation and leaves the map to
/// TrackingService.
class PlaceNavController extends GetxController {
  PlaceNavController({
    LatLng? Function()? positionOf,
    PlaceRouteFetcher? fetchRoute,
    bool Function()? hasActiveRide,
    bool Function()? hasPendingOffer,
    PlaceNavMap? map,
    this.autoTick = true,
    this.bindToApp = true,
  }) : _positionOf = positionOf ?? _defaultPosition,
       _fetchRoute = fetchRoute ?? fetchRoadRoute,
       _hasActiveRide = hasActiveRide ?? _defaultHasActiveRide,
       _hasPendingOffer = hasPendingOffer ?? _defaultHasPendingOffer,
       _map = map ?? MapCachePlaceNavMap();

  /// The app's shared instance (created on first use).
  static PlaceNavController ensure() => Get.isRegistered<PlaceNavController>()
      ? Get.find<PlaceNavController>()
      : Get.put(PlaceNavController(), permanent: true);

  static const double arriveRadiusM = 50;
  static const double rerouteOffRouteM = 80;
  static const Duration rerouteEvery = Duration(seconds: 20);
  static const Duration tickEvery = Duration(seconds: 1);
  static const Duration arrivedNoteFor = Duration(seconds: 6);

  final bool autoTick;
  final bool bindToApp;
  final LatLng? Function() _positionOf;
  final PlaceRouteFetcher _fetchRoute;
  final bool Function() _hasActiveRide;
  final bool Function() _hasPendingOffer;
  final PlaceNavMap _map;

  final Rxn<PlaceNavTarget> target = Rxn<PlaceNavTarget>();
  final RxnDouble remainingM = RxnDouble();
  final RxnInt etaSec = RxnInt();

  /// True once a road route is drawn (false while loading or when routing
  /// failed — the distance is then a straight line).
  final RxBool hasRoute = false.obs;
  final RxBool routeLoading = false.obs;

  /// An offer is on screen: the map is the offer's until it goes.
  final RxBool paused = false.obs;

  /// The place just reached, for the "You've arrived" note (clears itself).
  final Rxn<PlaceNavTarget> arrived = Rxn<PlaceNavTarget>();
  final Rxn<PlaceNavEnd> lastEnd = Rxn<PlaceNavEnd>();

  bool get isActive => target.value != null;

  final RouteFollower _follower = RouteFollower();

  /// How far the road route ends short of the place (RouteEndGap), or null.
  RouteEndGap? _endGap;
  double _routeDurationS = 0;
  int _gen = 0;
  Timer? _ticker;
  Timer? _arrivedTimer;
  DateTime? _lastReroute;
  Future<void>? _routeFuture;
  final List<Worker> _workers = [];

  /// The in-flight route request of the current navigation, for tests.
  @visibleForTesting
  Future<void>? get pendingRoute => _routeFuture;

  @override
  void onInit() {
    super.onInit();
    if (!bindToApp) return;
    if (Get.isRegistered<BookingController>()) {
      _workers.add(
        ever(
          Get.find<BookingController>().rxCurrentBooking,
          (_) => syncRideState(),
        ),
      );
    }
    if (Get.isRegistered<TrackingService>()) {
      _workers.add(
        ever(Get.find<TrackingService>().isTracking, (_) => syncRideState()),
      );
    }
    if (Get.isRegistered<AuthController>()) {
      _workers.add(
        ever(Get.find<AuthController>().isLoggedIn, (bool inn) {
          if (!inn && isActive) end(PlaceNavEnd.signedOut);
        }),
      );
    }
  }

  @override
  void onClose() {
    for (final w in _workers) {
      w.dispose();
    }
    _ticker?.cancel();
    _arrivedTimer?.cancel();
    super.onClose();
  }

  /// Starts navigating to [t]. Refused during a ride; needs a position.
  /// Returns as soon as navigation is on — the road route loads behind it.
  Future<PlaceNavStart> start(PlaceNavTarget t) async {
    if (_hasActiveRide()) return PlaceNavStart.blockedByRide;
    final from = _positionOf();
    if (from == null) return PlaceNavStart.noLocation;

    final gen = ++_gen;
    _follower.setRoute(const []);
    _endGap = null;
    _routeDurationS = 0;
    _lastReroute = null;
    hasRoute.value = false;
    _arrivedTimer?.cancel();
    arrived.value = null;
    lastEnd.value = null;
    target.value = t;
    remainingM.value = _metres(from, t.point);
    etaSec.value = null;
    paused.value = _hasPendingOffer();
    _began = false;
    _beginMapIfFree();

    _routeFuture = _loadRoute(gen, from, t.point);
    if (autoTick) {
      _ticker?.cancel();
      _ticker = Timer.periodic(tickEvery, (_) => tick());
    }
    tick();
    return PlaceNavStart.started;
  }

  Future<void> _loadRoute(int gen, LatLng from, LatLng to) async {
    routeLoading.value = true;
    PlaceRoute? route;
    try {
      route = await _fetchRoute(from, to);
    } catch (_) {
      route = null;
    }
    if (gen != _gen || !isActive) return; // ended or replaced meanwhile
    routeLoading.value = false;
    if (route == null || route.points.length < 2) {
      // A failed reroute keeps the route already drawn.
      tick();
      return;
    }
    _follower.setRoute(route.points);
    _map.carRoute(route.points);
    final gap = RouteEndGap.measure(route.points, to);
    _endGap = (gap != null && gap.isShort) ? gap : null;
    _routeDurationS = route.durationS;
    hasRoute.value = true;
    tick();
  }

  /// A ride became active (accepted here or from the car): navigation to the
  /// place ends and the map is left to the ride.
  void syncRideState() {
    if (isActive && _hasActiveRide()) end(PlaceNavEnd.rideAccepted);
  }

  /// One position update (1 Hz while active).
  void tick() {
    final t = target.value;
    if (t == null) return;
    if (_hasActiveRide()) {
      end(PlaceNavEnd.rideAccepted);
      return;
    }
    paused.value = _hasPendingOffer();
    final pos = _positionOf();
    if (pos == null) return;

    final straight = _metres(pos, t.point);
    if (straight <= arriveRadiusM) {
      end(PlaceNavEnd.arrived);
      return;
    }

    List<LatLng> line = const [];
    double remaining = straight;
    int? eta;
    if (_follower.hasRoute) {
      // A line that stops short of the place (RouteEndGap): nearer the place
      // than the line's end, the car is on the last stretch, not off route —
      // a reroute would end at the same spot behind it.
      final gap = _endGap;
      final pastLine = gap != null && gap.inConnectorZone(straight);
      final off = pastLine ? 0.0 : _follower.distanceToRoute(pos);
      if (off > rerouteOffRouteM) _maybeReroute(pos, t);
      final near = _follower.progress > 0 ? _follower.progress : null;
      _follower.progress = _follower.snap(pos, near: near, window: 150);
      final len = _follower.length;
      remaining = math.max(0, len - _follower.progress) + off;
      // The rest, from the line's end to the place, is still to drive.
      if (gap != null) {
        remaining =
            gap.remainingM(routeLeftM: remaining, straightToTargetM: straight);
      }
      if (len > 0 && _routeDurationS > 0) {
        eta = (_routeDurationS * (remaining / len)).round();
      }
      line = _follower.remainingFrom(_follower.progress);
    }
    remainingM.value = remaining;
    etaSec.value = eta;
    if (!paused.value) {
      _beginMapIfFree();
      _map.show(line, t.point);
    }
  }

  // Whether the map was switched into follow mode for this navigation;
  // a start made while an offer was showing does it on the first free tick.
  bool _began = false;

  void _beginMapIfFree() {
    if (paused.value || _began) return;
    _began = true;
    _map.begin();
  }

  void _maybeReroute(LatLng pos, PlaceNavTarget t) {
    final last = _lastReroute;
    if (last != null && DateTime.now().difference(last) < rerouteEvery) return;
    _lastReroute = DateTime.now();
    _routeFuture = _loadRoute(_gen, pos, t.point);
  }

  /// Ends navigation. Arrival leaves a short "You've arrived" note.
  void end(PlaceNavEnd reason) {
    final t = target.value;
    if (t == null) return;
    _gen++;
    _ticker?.cancel();
    _ticker = null;
    target.value = null;
    remainingM.value = null;
    etaSec.value = null;
    hasRoute.value = false;
    routeLoading.value = false;
    _follower.setRoute(const []);
    lastEnd.value = reason;
    final wasPaused = paused.value;
    paused.value = false;
    if (reason != PlaceNavEnd.rideAccepted) {
      // An offer still on screen owns the polylines and its own flag.
      _map.clear(restoreCamera: !wasPaused, keepMarker: wasPaused);
    }
    if (reason == PlaceNavEnd.arrived) {
      arrived.value = t;
      _arrivedTimer?.cancel();
      _arrivedTimer = Timer(arrivedNoteFor, () => arrived.value = null);
    }
  }

  void dismissArrived() {
    _arrivedTimer?.cancel();
    arrived.value = null;
  }

  // ── Defaults (the app's own services) ─────────────────────────────────

  static LatLng? _defaultPosition() => MapCacheService().cachedLocation;

  static bool _defaultHasActiveRide() {
    if (Get.isRegistered<TrackingService>() &&
        Get.find<TrackingService>().isTracking.value) {
      return true;
    }
    if (!Get.isRegistered<BookingController>()) return false;
    return Get.find<BookingController>().currentBooking?.isActiveRide == true;
  }

  static bool _defaultHasPendingOffer() {
    if (!Get.isRegistered<BookingController>()) return false;
    return Get.find<BookingController>().currentBooking?.isOpenRequest == true;
  }

  /// The fastest road route (Mapbox first, then OSRM — RoadRoutes).
  static Future<PlaceRoute?> fetchRoadRoute(LatLng from, LatLng to) async {
    final r = (await RoadRoutes.fetch(
      origin: from,
      destination: to,
      smart: false,
    ))?.fastest;
    if (r == null) return null;
    return PlaceRoute(
      points: r.points,
      distanceM: r.distanceM,
      durationS: r.durationS,
    );
  }

  static double _metres(LatLng a, LatLng b) {
    const r = 6371000.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180;
    final dLng = (b.longitude - a.longitude) * math.pi / 180;
    final la1 = a.latitude * math.pi / 180;
    final la2 = b.latitude * math.pi / 180;
    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(la1) * math.cos(la2) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(h)));
  }

  /// Straight-line metres between two points (shared with the UI).
  static double metresBetween(LatLng a, LatLng b) => _metres(a, b);
}

/// [PlaceNavMap] on the home map's shared [MapCacheService].
class MapCachePlaceNavMap implements PlaceNavMap {
  static const String polylineId = 'place_nav';

  MapCacheService get _mc => MapCacheService();
  LatLng? _flag;
  bool _routedCar = false;
  int _lastLen = -1;
  LatLng? _lastHead;

  bool _ownsPolylines() =>
      _mc.cachedPolylines.any((p) => p.polylineId.value.startsWith(polylineId));

  bool _hasFlag() =>
      _mc.cachedMarkers.any((m) => m.markerId.value == 'destination');

  @override
  void begin() {
    _flag = null;
    _lastLen = -1;
    // The driving view, as on a ride: heading-up, pitched by speed.
    _mc.setNavigationDrivingView(true);
    _mc.setFollowCarCamera(true);
    _mc.resumeNavigationCamera();
  }

  @override
  void show(List<LatLng> route, LatLng destination) {
    if (_flag != destination || !_hasFlag()) {
      _flag = destination;
      _mc.setDestinationMarker(destination);
    }
    if (route.length >= 2) {
      // Re-send the line only when it changed (a few metres of progress) or
      // something else (an offer preview) replaced it.
      final head = route.first;
      final moved =
          _lastHead == null ||
          PlaceNavController.metresBetween(_lastHead!, head) > 4;
      if (moved || route.length != _lastLen || !_ownsPolylines()) {
        _lastHead = head;
        _lastLen = route.length;
        final lines = {...RouteGradient.build(polylineId, route)};
        // The road route stops short of the place: a dashed line on to it.
        final gap = RouteEndGap.measure(route, destination);
        if (gap != null && gap.isShort) {
          lines.add(
            Polyline(
              polylineId: const PolylineId('${polylineId}_end'),
              points: gap.connector,
              color: RidenColors.routeCoreEnd,
              width: 5,
              zIndex: 3,
              patterns: [PatternItem.dash(10), PatternItem.gap(8)],
            ),
          );
        }
        _mc.updatePolylines(lines);
      }
    } else if (_ownsPolylines()) {
      _mc.updatePolylines({});
    }
  }

  @override
  void carRoute(List<LatLng> route) {
    _routedCar = route.length >= 2;
    _mc.setRouteForCar(route);
  }

  @override
  void clear({required bool restoreCamera, required bool keepMarker}) {
    if (_ownsPolylines()) _mc.updatePolylines({});
    if (_routedCar) {
      _routedCar = false;
      _mc.setRouteForCar(const []);
    }
    if (!keepMarker && _flag != null) _mc.clearDestinationMarker();
    _flag = null;
    _lastHead = null;
    _lastLen = -1;
    _mc.setNavigationDrivingView(false);
    if (restoreCamera) _mc.endNavigation();
  }
}
