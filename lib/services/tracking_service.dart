import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter/painting.dart' show Color;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/map/live_car_smoother.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/gps_fix.dart';
import 'package:riden_driver_app/services/near_destination.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/offline_layer.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/nav_guidance.dart';
import 'package:riden_driver_app/services/road_routes.dart';
import 'package:riden_driver_app/services/route_end_gap.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/services/route_congestion.dart';
import 'package:riden_driver_app/services/route_traffic.dart';
import 'package:riden_driver_app/services/shared_route_sync.dart';
import 'package:riden_driver_app/services/smart_routing.dart';
import 'package:riden_driver_app/services/tts_service.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/route_gradient.dart';
import 'package:riden_driver_app/utils/session_secrets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// Determines what drives the car marker's movement once tracking starts.
enum TrackingMode {
  real, // Streams the device's real, continuous GPS — the car only
  // moves when the driver's phone actually reports movement.
  simulated, // Synthetic 100 m/5 s auto-stepping along the route — dev/testing only.
}

class TrackingService extends GetxService {
  // =========================================================
  // MODE SWITCH — change this to flip between real & simulated
  // =========================================================
  static const TrackingMode mode = TrackingMode.real;

  /// How many metres the driver advances toward the target on each tick.
  static const double stepMeters = 100.0;

  /// Arrival threshold — within this distance the driver is considered arrived.
  static const double arrivalThresholdMeters = 30.0;

  /// Radius at which the Arrive button unlocks, per product requirement —
  /// distinct from [arrivalThresholdMeters], which still gates the actual
  /// ARRIVED_PICKUP phase transition below.
  static const double nearPickupThresholdMeters = 50.0;

  // Observable state exposed to the UI
  final isTracking = false.obs;

  /// True once the driver is within [nearPickupThresholdMeters] of the
  /// pickup point while EN_ROUTE_PICKUP. Drives the Arrive button's enabled
  /// state in home.dart.
  final isNearPickup = false.obs;

  // ── Phase 1 trip gates ────────────────────────────────────────────────
  final StreamController<GpsFix> _fixes = StreamController<GpsFix>.broadcast();

  /// Every raw GPS reading (accuracy and speed included), for the auto-arrive
  /// and "At destination?" gates. Nothing is emitted unless someone listens.
  Stream<GpsFix> get fixes => _fixes.stream;

  /// `near_destination` from the last `GET /driver-rides/{id}/live` (API #269),
  /// or null when the server does not send it (an older API).
  final Rxn<bool> nearDestination = Rxn<bool>();

  /// The ride's final drop-off point as `[lat, lng]`.
  List<double> get dropoffTarget => List.unmodifiable(_dropoffTarget);

  /// The pickup point as `[lat, lng]`.
  List<double> get pickupTarget => List.unmodifiable(_pickupTarget);

  LatLng? get _currentGpsPosition {
    if (!_hasRealFix || currentLat.value == 0 || currentLng.value == 0) {
      return null;
    }
    return LatLng(currentLat.value, currentLng.value);
  }

  /// Use the driver's latest real GPS fix as the pickup point after arrival.
  Future<LatLng?> capturePickupAtCurrentLocation() async {
    final point = _currentGpsPosition;
    if (point == null) return null;

    _pickupTarget = [point.latitude, point.longitude];
    _pickupNav = null;
    await MapCacheService().setPickupMarker(point);
    return point;
  }

  /// Get a fresh device GPS fix for recording where the ride actually ended.
  Future<LatLng?> captureDropoffAtCurrentLocation() async {
    if (!_hasRealFix) {
      debugPrint('Cannot record ride drop-off: no real GPS fix was received.');
      return null;
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        debugPrint('Cannot record ride drop-off: location services are off.');
        return null;
      }
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        debugPrint(
          'Cannot record ride drop-off: location permission is unavailable.',
        );
        return null;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
        ),
      ).timeout(const Duration(seconds: 10));
      final age = DateTime.now().difference(position.timestamp).abs();
      if (age > const Duration(seconds: 30) ||
          !position.accuracy.isFinite ||
          position.accuracy > 50 ||
          !position.latitude.isFinite ||
          !position.longitude.isFinite ||
          position.latitude < -90 ||
          position.latitude > 90 ||
          position.longitude < -180 ||
          position.longitude > 180) {
        debugPrint(
          'Cannot record ride drop-off: GPS did not return a fresh valid fix.',
        );
        return null;
      }

      currentLat.value = position.latitude;
      currentLng.value = position.longitude;
      if (position.heading >= 0) currentHeading.value = position.heading;
      _hasRealFix = true;
      _dropoffTarget = [position.latitude, position.longitude];
      final point = LatLng(position.latitude, position.longitude);
      MapCacheService().setDestinationMarker(point);
      return point;
    } catch (error) {
      debugPrint('Could not capture a fresh GPS drop-off: $error');
      return null;
    }
  }

  /// Ride stops still ahead of the final drop-off.
  bool get hasPendingStops => _pendingStops.isNotEmpty;

  /// The tracking leg currently running (`EN_ROUTE_PICKUP`, ...).
  String get currentPhase => phase.value;
  final currentLat = 0.0.obs;
  final currentLng = 0.0.obs;
  final currentHeading = 0.0.obs;
  // Live time + distance of the current tracking leg (driver→pickup, then
  // pickup→destination), from OSRM. Updates each time the route is drawn.
  final routeDistanceKm = 0.0.obs;
  final routeDurationMin = 0.obs;
  final phase = 'IDLE'
      .obs; // IDLE | EN_ROUTE_PICKUP | ARRIVED_PICKUP | EN_ROUTE_DROPOFF | COMPLETED

  /// True once a live fix came within [arrivalThresholdMeters] of the
  /// destination on the drop-off leg (unlocks "Drop Off Complete"). Unlike
  /// the old flip to COMPLETED it keeps the trip tracked: a pass-by on the
  /// far carriageway or the block before a U-turn must not freeze the car,
  /// the camera and the rider's map for the rest of the trip.
  final reachedDropoff = false.obs;

  // Internal — simulated mode only
  Timer? _moveTimer;
  // Real mode — continuous live GPS stream driving the car marker.
  StreamSubscription<Position>? _positionSub;
  DateTime? _lastPostTime;
  // Periodic live ETA/distance refresh from the driver's real GPS.
  Timer? _metricsTimer;

  // When no road route can be had, the line is left off and fetched again
  // here (see _scheduleRouteRetry) rather than faked with a straight line.
  Timer? _routeRetry;
  int _routeRetries = 0;
  // Bumped by every route draw and by _cleanup: a response that comes back
  // after a newer draw, a leg change or stopTracking is stale and dropped.
  int _routeEpoch = 0;
  // Destination (+ stops) of the line currently on the map. A failed refresh
  // towards the SAME destination keeps that line; a different one clears it.
  String? _routeKey;

  // Live traffic on the route line (amber/red stretches). Null = none known;
  // the line is then the plain brand gradient.
  RouteTraffic? _traffic;
  List<TrafficLevel>? _fullLevels; // per segment of _routePoints
  Timer? _trafficTimer;
  int _trafficEpoch = 0;

  // ── Turn-by-turn ──────────────────────────────────────────────────────
  /// The next manoeuvre and its distance, for the banner (null: no route).
  final Rxn<NavState> nav = Rxn<NavState>();

  /// Spoken guidance on/off — the driver's choice, remembered.
  final RxBool navVoice = true.obs;
  final NavGuidance guidance = NavGuidance();
  static const _navVoicePref = 'nav_voice_enabled';

  Future<void> setNavVoice(bool on) async {
    navVoice.value = on;
    if (!on) unawaited(TtsService().stop());
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_navVoicePref, on);
    } catch (_) {}
  }

  /// A real GPS fix has been seen this session — until then the position is a
  /// placeholder and must not be sent to the backend as the driver's location.
  bool _hasRealFix = false;
  DateTime? _lastRerouteAt;
  double _routeMin0 = 0; // the drawn route's duration, for the stops countdown
  String? _warnedRouteKey;
  // Trims the drawn route to what is still ahead of the car (see
  // _startFlowAnimation) and remembers what was last sent to the map.
  Timer? _flowTimer;
  LatLng? _lastPushedHead;
  int _lastPushedLen = 0;

  // Route coordinates — always seeded from the accepted booking
  List<double> _pickupTarget = [0, 0];
  List<double> _dropoffTarget = [0, 0];
  String _dropoffTitle = '';
  String _dropoffAddress = '';
  // Stops still to visit, in order, as [lat, lng] — drawn as route waypoints.
  List<List<double>> _pendingStops = const [];

  // Polyline traversal state
  List<LatLng> _routePoints = [];
  int _currentRouteIndex = 0;

  String _rideId = '';

  // ── Smart routing (Phase K Item 5) ────────────────────────────────────
  /// The two-option route preview ("Fastest · U-turn required" / "Avoid
  /// U-turn · +N min") while it is on screen; null otherwise. It opens only
  /// when a new leg's fastest route needs a U-turn, and applies its
  /// highlighted option by itself after [routeChoiceTimeout].
  final Rxn<RouteChoicePrompt> routeChoice = Rxn<RouteChoicePrompt>();
  static const Duration routeChoiceTimeout = Duration(seconds: 10);
  Timer? _choiceTimer;
  RouteOption? _legChoice; // chosen for the leg on the map
  RouteOption _drawnOption = RouteOption.fastest;
  List<LatLng>? _altPoints; // the other option, dimmed, while asking
  /// OSRM's routable point for the pickup (the curb the car can reach).
  /// Driver navigation only — the rider's pin never moves.
  LatLng? _pickupNav;
  static const double _pickupSnapMaxM = 60;

  /// How far the drawn route ends short of the leg's real target (an
  /// airport curb the road network stops short of); null when it reaches
  /// it, or with no route. See RouteEndGap.
  RouteEndGap? _endGap;

  /// The leg the one bounded re-request was made for.
  String? _endRetryKey;

  /// The leg whose bounded re-request ended nearer: its redraws (reroutes,
  /// the GPS refine) ask that way first.
  String? _boundedEndKey;
  ({LatLng origin, List<LatLng>? waypoints, LatLng destination})? _lastLeg;

  // ── Route-deviation detection (real mode only) ──────────────────────────
  //
  // A missed turn shows up as the driver's GPS fix landing further and
  // further from the drawn route. Require several consecutive fixes past
  // the threshold, not just one, so a single noisy GPS ping (or a brief
  // detour around a parked truck) doesn't trigger a reroute.
  static const double _deviationThresholdMeters = 45.0;
  static const int _deviationFixesRequired = 3;
  static const Duration _rerouteCooldown = Duration(seconds: 15);
  int _deviationStreak = 0;
  bool _isRerouting = false;

  @override
  void onInit() {
    super.onInit();
    SharedPreferences.getInstance()
        .then((p) {
          navVoice.value = p.getBool(_navVoicePref) ?? true;
        })
        .catchError((_) {});
  }

  @override
  void onClose() {
    _cleanup();
    _fixes.close();
    super.onClose();
  }

  // ----------------------------------------------------------
  // PUBLIC API
  // ----------------------------------------------------------

  /// Call when the driver accepts a booking and heads to pickup.
  Future<void> startPickup(BookingModel booking) async {
    _cleanup(); // cancel any running timer first
    _hasRealFix = false;
    // A new ride lifts a 4403/4404 block on the driver socket.
    try {
      DriverSocketService.I.clearTerminalBlock();
    } catch (_) {}
    final mapCache = MapCacheService();
    mapCache.setCarTrackingActive(true);
    mapCache.setFollowCarCamera(true);
    // The tracking endpoint is keyed by the Mongo ride id, not the int id.
    _rideId = booking.stringId ?? booking.id.toString();

    // Always seed route coordinates from the real booking data
    _pickupTarget = [booking.pickupLat, booking.pickupLng];
    _dropoffTarget = [booking.dropoffLat, booking.dropoffLng];
    _dropoffTitle = booking.destinationTitle;
    _dropoffAddress = booking.destinationAddress;
    _pendingStops = _stopsOf(booking);

    // Seed a position SYNCHRONOUSLY first so the route draws immediately —
    // unlike startDropoff() (which snaps to an already-known point with no
    // waiting), waiting here on a real GPS fix (which can take up to 8s, or
    // hang) would stall/skip the very first polyline draw. Real GPS refines
    // it afterwards, in the background, without blocking this first draw.
    // Start from where the driver REALLY is: the live location stream, else
    // the OS's last known fix. This used to start from the previous ride's
    // drop-off (or, on the first ride, an invented point ~1 km south-west of
    // the pickup), so the first route, ETA and camera were for the wrong
    // place until the GPS refine below landed seconds later.
    final here = _bestKnownPosition() ?? await _lastKnownPosition();
    if (here != null) {
      currentLat.value = here.latitude;
      currentLng.value = here.longitude;
      _hasRealFix = true;
    }

    _routeKey = null; // a new ride never inherits the last ride's line
    _pickupNav = null;
    _lastLegWasDropoff = false;
    _beginMovePhase('EN_ROUTE_PICKUP');
    isNearPickup.value = false;

    // Approach route: Driver -> Pickup only. The destination leg is drawn
    // separately once the driver has picked the passenger up (see
    // showDropoffRoute()) — the route line must not extend past pickup
    // while still approaching it.
    // (With no position at all yet, nothing is drawn from a made-up origin:
    // the GPS refine below draws as soon as the first fix arrives.)
    if (currentLat.value != 0 || currentLng.value != 0) {
      await _drawTrackingRoute(
        LatLng(currentLat.value, currentLng.value),
        null, // no waypoint
        LatLng(_pickupTarget[0], _pickupTarget[1]), // destination = pickup
      );
    }
    // Red pin at the final destination, visible from the start of the trip
    // (this is a marker, not the route line — unaffected by the above).
    MapCacheService().setDestinationMarker(
      LatLng(_dropoffTarget[0], _dropoffTarget[1]),
    );
    // Pickup pin at the pickup point — hidden once the ride starts (see
    // showDropoffRoute()), since the passenger is then inside the car, not
    // waiting at the curb anymore. The passenger's own marker is separate
    // (setPassengerMarker, for a live position away from the pin).
    MapCacheService().setPickupMarker(
      LatLng(_pickupTarget[0], _pickupTarget[1]),
    );
    _syncStopMarkers(booking);

    // Place the car icon at the driver's current position (polyline start) —
    // only when there is one; (0, 0) is "no position yet", not a place.
    if (currentLat.value != 0 || currentLng.value != 0) {
      await MapCacheService().setDriverCarMarkerAtExactLocation(
        LatLng(currentLat.value, currentLng.value),
        heading: currentHeading.value,
      );

      MapCacheService().updateLocation(
        LatLng(currentLat.value, currentLng.value),
        heading: currentHeading.value,
      );
    }

    // Live ETA + distance from the driver's real GPS to the pickup, refreshed
    // as the driver moves closer.
    _startLiveMetrics();

    // Refine with the device's real GPS fix in the background, then redraw
    // the route from the accurate position — this never blocks the first
    // (already-visible) line drawn above.
    if (mode == TrackingMode.real) {
      unawaited(() async {
        try {
          final seedLat = currentLat.value, seedLng = currentLng.value;
          await _seedRealPosition();
          if (phase.value != 'EN_ROUTE_PICKUP') return;
          // The first draw may have used an old last-known fix; when the real
          // fix is far from it, frame the new route instead of leaving the old
          // overview on screen.
          final moved = (seedLat == 0 && seedLng == 0)
              ? double.infinity
              : Geolocator.distanceBetween(
                  seedLat,
                  seedLng,
                  currentLat.value,
                  currentLng.value,
                );
          await _drawTrackingRoute(
            LatLng(currentLat.value, currentLng.value),
            null,
            LatLng(_pickupTarget[0], _pickupTarget[1]),
            refit: moved > 300,
          );
          await MapCacheService().setDriverCarMarkerAtExactLocation(
            LatLng(currentLat.value, currentLng.value),
            heading: currentHeading.value,
          );
        } catch (error) {
          debugLog('📍 [TrackingService] GPS route refresh failed: $error');
        }
      }());
    }
  }

  /// A numbered pin for every stop not yet done (numbered by place in the
  /// whole ride, so finishing stop 1 leaves "2" as it was).
  void _syncStopMarkers(BookingModel b) {
    final pins = <int, LatLng>{
      for (var i = 0; i < b.stops.length; i++)
        if (!b.stops[i].isDone) i + 1: LatLng(b.stops[i].lat, b.stops[i].lng),
    };
    if (pins.isEmpty) {
      MapCacheService().clearStopMarkers();
    } else {
      MapCacheService().setStopMarkers(pins);
    }
  }

  static List<List<double>> _stopsOf(BookingModel b) =>
      b.stops.where((s) => !s.isDone).map((s) => [s.lat, s.lng]).toList();

  /// The passenger added a stop or changed the destination mid-ride
  /// (socket `ride_route_updated`): take the new targets and redraw the
  /// current leg from where the car is now.
  Future<void> applyRouteChange(BookingModel booking) async {
    _dropoffTarget = [booking.dropoffLat, booking.dropoffLng];
    _dropoffTitle = booking.destinationTitle;
    _dropoffAddress = booking.destinationAddress;
    _pendingStops = _stopsOf(booking);
    _syncStopMarkers(booking);
    // A new destination (or a stop added) must be reached again.
    reachedDropoff.value = false;
    if (phase.value == 'EN_ROUTE_DROPOFF' ||
        (phase.value == 'EN_ROUTE_PICKUP' || phase.value == 'ARRIVED_PICKUP') &&
            _lastLegWasDropoff) {
      await showDropoffRoute();
    }
  }

  bool _lastLegWasDropoff = false;

  /// The rider agreed to meet at [point] instead (`pickup_moved`, before the
  /// trip starts): the pickup leg now ends there. The pin moves, and the
  /// route is redrawn from where the car is — a new leg, so the rider's
  /// shared line (SharedRouteSync) follows. After the trip started nothing
  /// changes on the map.
  Future<void> movePickup(LatLng point) async {
    if (phase.value == 'EN_ROUTE_DROPOFF' ||
        phase.value == 'IDLE' ||
        phase.value == 'COMPLETED') {
      return;
    }
    _pickupTarget = [point.latitude, point.longitude];
    _pickupNav = null;
    _lastLegWasDropoff = false;
    await MapCacheService().setPickupMarker(point);
    if (currentLat.value == 0 && currentLng.value == 0) return;
    await _drawTrackingRoute(
      LatLng(currentLat.value, currentLng.value),
      null,
      point,
      refit: true,
    );
  }

  /// Call when the driver taps "Picked Up" — passenger is now in the car.
  /// Draw the next leg as soon as the driver confirms arrival at pickup.
  Future<void> showDropoffRoute() async {
    _lastLegWasDropoff = true;
    // Once the ride is under way the passenger is in the car, not waiting at
    // the curb — the pickup pin and the passenger's own marker only make sense
    // before that. (This also runs when the driver taps Arrive, while the
    // passenger is still boarding: the pin stays until the ride starts.)
    if (phase.value == 'EN_ROUTE_DROPOFF') {
      MapCacheService().clearPickupMarker();
      MapCacheService().clearPassengerMarker();
    }
    final origin = currentLat.value != 0 && currentLng.value != 0
        ? LatLng(currentLat.value, currentLng.value)
        : LatLng(_pickupTarget[0], _pickupTarget[1]);
    await _drawTrackingRoute(
      origin,
      _pendingStops.map((s) => LatLng(s[0], s[1])).toList(),
      LatLng(_dropoffTarget[0], _dropoffTarget[1]),
    );
    MapCacheService().setDestinationMarker(
      LatLng(_dropoffTarget[0], _dropoffTarget[1]),
      title: _dropoffTitle,
      address: _dropoffAddress,
    );
    await MapCacheService().setDriverCarMarkerAtExactLocation(
      origin,
      heading: currentHeading.value,
    );
  }

  /// Start moving on the already-visible pickup-to-destination leg.
  ///
  /// [resume] is the booking when the app is reopened mid-ride: nothing has
  /// set the targets then (they were 0,0 — no route, no ETA, and a drop-off
  /// that could never unlock), and the driver is NOT at the pickup, so the
  /// route starts from where they really are.
  Future<void> startDropoff({BookingModel? resume}) async {
    final mapCache = MapCacheService();
    mapCache.setCarTrackingActive(true);
    mapCache.setFollowCarCamera(true);
    if (resume != null) {
      _rideId = resume.stringId ?? resume.id.toString();
      _pickupTarget = [resume.pickupLat, resume.pickupLng];
      _dropoffTarget = [resume.dropoffLat, resume.dropoffLng];
      _dropoffTitle = resume.destinationTitle;
      _dropoffAddress = resume.destinationAddress;
      _pendingStops = _stopsOf(resume);
      _syncStopMarkers(resume);
      _routeKey = null; // a cold resume has nothing on the map to keep
      final here = _bestKnownPosition() ?? await _lastKnownPosition();
      if (here != null) {
        currentLat.value = here.latitude;
        currentLng.value = here.longitude;
        _hasRealFix = true;
      }
    } else {
      // Snap current location to exactly the pickup point
      currentLat.value = _pickupTarget[0];
      currentLng.value = _pickupTarget[1];
    }

    _beginMovePhase('EN_ROUTE_DROPOFF');
    // Clear the driver->pickup route and draw pickup->dropoff.
    await showDropoffRoute();

    // Place car at pickup (start of the dropoff route)
    MapCacheService().updateLocation(
      LatLng(currentLat.value, currentLng.value),
      heading: currentHeading.value,
    );

    // Live ETA + distance to the drop-off. _beginMovePhase()'s cleanup
    // stopped the pickup leg's refresh, and nothing restarted it: the trip
    // panel kept the first route's "mins left · km" for the whole ride.
    _startLiveMetrics();
  }

  /// Call on trip completion, cancellation, or screen disposal.
  void stopTracking() {
    _cleanup();
    _routeKey = null;
    _legChoice = null;
    _pickupNav = null;
    _lastLeg = null;
    _endRetryKey = null;
    _boundedEndKey = null;
    final mapCache = MapCacheService();
    mapCache.setCarTrackingActive(false);
    mapCache.setFollowCarCamera(false);
    isTracking.value = false;
    phase.value = 'IDLE';
    reachedDropoff.value = false;
    MapCacheService().updatePolylines({});
    mapCache.setRouteForCar(const []);
    mapCache.clearDestinationMarker();
    mapCache.clearPickupMarker();
    mapCache.clearStopMarkers();
    mapCache.clearPassengerMarker();
    // Keep the car on the map (it's still the driver's position) and drop
    // back from the tilted driving view to the flat north-up map.
    mapCache.endNavigation();
  }

  /// Stop live navigation but keep a final pickup-to-actual-drop-off route
  /// visible on the map while the completion sheet is shown.
  Future<void> showCompletedEarlyDropoffRoute({
    required BookingModel booking,
    required LatLng destination,
  }) async {
    _cleanup();
    _routeKey = null;
    _legChoice = null;
    _pickupNav = null;
    _lastLeg = null;
    _pickupTarget = [booking.pickupLat, booking.pickupLng];
    _dropoffTarget = [destination.latitude, destination.longitude];
    _dropoffTitle = booking.destinationTitle;
    _dropoffAddress = booking.destinationAddress;
    _pendingStops = const [];
    _routePoints = [];
    _currentRouteIndex = 0;
    isTracking.value = false;
    phase.value = 'COMPLETED';

    final mapCache = MapCacheService();
    mapCache.setCarTrackingActive(false);
    mapCache.setFollowCarCamera(false);
    mapCache.updatePolylines({});
    mapCache.setRouteForCar(const []);
    mapCache.clearStopMarkers();
    mapCache.clearPassengerMarker();
    mapCache.clearPickupMarker();
    mapCache.clearDestinationMarker();
    await mapCache.endNavigation();
    await mapCache.setPickupMarker(
      LatLng(booking.pickupLat, booking.pickupLng),
      title: booking.pickupTitle,
      address: booking.pickupAddress,
    );
    mapCache.setDestinationMarker(
      destination,
      title: booking.destinationTitle,
      address: booking.destinationAddress,
    );

    try {
      final options = await RoadRoutes.fetch(
        origin: LatLng(booking.pickupLat, booking.pickupLng),
        destination: destination,
        smart: false,
      );
      final points = options?.fastest.points;
      if (points == null || points.length < 2) {
        debugPrint('No road route available for the early drop-off.');
        return;
      }

      _routePoints = points;
      mapCache.updatePolylines(RouteGradient.build('tracking_route', points));
      final bounds = LatLngBounds(
        southwest: LatLng(
          points.map((point) => point.latitude).reduce(min),
          points.map((point) => point.longitude).reduce(min),
        ),
        northeast: LatLng(
          points.map((point) => point.latitude).reduce(max),
          points.map((point) => point.longitude).reduce(max),
        ),
      );
      await mapCache.fitBounds(bounds, bottomInsetFraction: 0.45);
    } catch (error) {
      debugPrint('Failed to draw the completed early drop-off route: $error');
    }
  }

  // ----------------------------------------------------------
  // POSITION SEED (real GPS only)
  // ----------------------------------------------------------

  /// Where this leg is heading, for handing off to another navigation app:
  /// the pickup, then the next ride stop, then the drop-off. Null between legs
  /// or before the ride's targets are known.
  ({LatLng point, String label})? get currentTarget {
    LatLng? p(List<double> t) =>
        (t.length == 2 && (t[0] != 0 || t[1] != 0)) ? LatLng(t[0], t[1]) : null;
    switch (phase.value) {
      case 'EN_ROUTE_PICKUP':
      case 'ARRIVED_PICKUP':
        final a = p(_pickupTarget);
        if (a == null) return null;
        // The routable curb point when OSRM gave one (never the rider's pin
        // moved — this is only where the car is sent).
        return (point: _pickupNav ?? a, label: 'pickup');
      case 'EN_ROUTE_DROPOFF':
        if (_pendingStops.isNotEmpty) {
          final s = p(_pendingStops.first);
          if (s != null) return (point: s, label: 'next stop');
        }
        final d = p(_dropoffTarget);
        return d == null ? null : (point: d, label: 'drop-off');
      default:
        return null;
    }
  }

  /// The live location stream's latest fix, if there is one.
  LatLng? _bestKnownPosition() {
    try {
      if (Get.isRegistered<LocationController>()) {
        final p = Get.find<LocationController>().currentPosition;
        if (p != null) return LatLng(p.latitude, p.longitude);
      }
    } catch (_) {}
    return null;
  }

  /// The OS's last known fix (fast, may be a little old), if any.
  Future<LatLng?> _lastKnownPosition() async {
    try {
      final p = await Geolocator.getLastKnownPosition();
      if (p != null) return LatLng(p.latitude, p.longitude);
    } catch (_) {}
    return null;
  }

  Future<void> _seedRealPosition() async {
    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied) {
        debugLog(
          '📍 [TrackingService] Location permission denied — no fallback location',
        );
        return;
      }
    }
    if (perm == LocationPermission.deniedForever) {
      debugLog(
        '📍 [TrackingService] Location permission permanently denied — no fallback location',
      );
      return;
    }

    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      ).timeout(const Duration(seconds: 8));
      if (!_isUsableGpsFix(pos)) {
        debugLog(
          '📍 [TrackingService] GPS seed unusable: '
          '${pos.accuracy.toStringAsFixed(1)} m accuracy',
        );
        return;
      }
      currentLat.value = pos.latitude;
      currentLng.value = pos.longitude;
      _hasRealFix = true;
      // Geolocator reports heading as -1 when there's no compass fix (stationary
      // or indoors). Guard it here the same way _onRealPosition does, otherwise
      // -1 leaks into state and gets POSTed as an invalid bearing.
      if (pos.heading >= 0) currentHeading.value = pos.heading;
      debugLog(
        '📍 [TrackingService] Seeded real GPS: ${pos.latitude}, ${pos.longitude}',
      );
    } catch (e) {
      debugLog(
        '📍 [TrackingService] GPS seed error: $e — no fallback location',
      );
    }
  }

  /// Whether a fix's course is the way the car is going. A stopped or
  /// crawling phone's course is noise — Android reports 0 (north) when
  /// stopped — and taking it turned the car (and, through the posted
  /// heading, the rider's view of it) at every red light.
  @visibleForTesting
  static bool courseIsReal({required double heading, required double speedMps}) =>
      heading.isFinite &&
      heading >= 0 &&
      (speedMps < 0 || speedMps >= LiveCarSmoother.courseMinSpeed);

  bool _isUsableGpsFix(Position position) {
    if (!position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude < -90 ||
        position.latitude > 90 ||
        position.longitude < -180 ||
        position.longitude > 180 ||
        !position.accuracy.isFinite ||
        position.accuracy < 0 ||
        position.accuracy > 100) {
      return false;
    }
    final age = DateTime.now().difference(position.timestamp).abs();
    return age <= const Duration(seconds: 60);
  }

  static const _locationPermissionChannel = MethodChannel(
    'riden/location_permissions',
  );

  /// iOS only: geolocator's own requestPermission() can never reach
  /// "Always" on this app — its native handler checks for
  /// NSLocationWhenInUseUsageDescription first and, because that key
  /// (correctly) also exists here for the app's other foreground-only
  /// location use, always takes that branch and stops, even on repeat
  /// calls once a status is set. The only way to actually offer the
  /// "Always" upgrade is CLLocationManager.requestAlwaysAuthorization(),
  /// called natively (see LocationPermissionBridge.swift).
  ///
  /// Only fires while still at "while in use" — a no-op once the driver is
  /// already at "always", and if they're at "denied" there's nothing to
  /// escalate. iOS itself decides whether to actually show the upgrade
  /// dialog (it won't re-show one the driver already dismissed), so this
  /// can be called at the start of every ride without spamming a prompt.
  Future<void> _maybeUpgradeToAlwaysAuthorization() async {
    try {
      if (await Geolocator.checkPermission() != LocationPermission.whileInUse) {
        return;
      }
      await _locationPermissionChannel.invokeMethod(
        'requestAlwaysAuthorization',
      );
    } catch (e) {
      // Best-effort only — foreground tracking (already granted) is
      // unaffected either way.
      debugPrint('📍 [TrackingService] Always-upgrade request failed: $e');
    }
  }

  // ----------------------------------------------------------
  // MOVE ENGINE
  // ----------------------------------------------------------

  void _beginMovePhase(String newPhase) {
    _cleanup();
    phase.value = newPhase;
    reachedDropoff.value = false;
    isTracking.value = true;
    // A new leg draws its own fresh route — any deviation streak counted
    // against the previous leg's route no longer means anything.
    _deviationStreak = 0;

    if (mode == TrackingMode.simulated) {
      _beginSimulatedMove();
    } else {
      _beginRealMove();
    }
  }

  /// Real mode — driven by the device's actual GPS, reported continuously
  /// (distanceFilter: 0) so the marker has fresh data to move against.
  /// Each fix is fed straight into MapCacheService().animateCarTo(), which
  /// already snaps it onto the drawn route and glides the marker smoothly —
  /// so this only needed to swap the DATA SOURCE, not touch that animation.
  void _beginRealMove() {
    // bestForNavigation is what turn-by-turn apps use: iOS raises the GPS
    // sample rate and fuses in motion sensors, giving a steadier stream than
    // plain `high`.
    const accuracy = LocationAccuracy.bestForNavigation;
    // 0 = report on every fix (~1/sec) instead of waiting for 5m of travel.
    // At walking pace a 5m filter meant a position only every ~3.5s, so the
    // car dead-reckoned blind for seconds and then snapped — that gap is what
    // read as jumping. Continuous fixes are what made Freeway Drive look
    // smooth, and this gives the real device the same cadence.
    //
    // Costs more battery, and a stationary phone will jitter a little; the
    // route snapping plus the speed decay in MapCacheService absorb that, and
    // backend POSTs stay throttled to one per 3s regardless.
    const distanceFilter = 0;
    // iOS needs its own settings subclass to ask for background delivery at
    // all — the plain LocationSettings (still used on Android, unchanged)
    // never sets allowsBackgroundLocationUpdates, so a backgrounded app would
    // stop receiving fixes there even with "Always" permission granted.
    final settings = Platform.isIOS
        ? AppleSettings(
            accuracy: accuracy,
            distanceFilter: distanceFilter,
            allowBackgroundLocationUpdates: true,
            showBackgroundLocationIndicator: true,
          )
        : const LocationSettings(
            accuracy: accuracy,
            distanceFilter: distanceFilter,
          );
    if (Platform.isIOS) unawaited(_maybeUpgradeToAlwaysAuthorization());
    _positionSub = Geolocator.getPositionStream(locationSettings: settings)
        .listen(
          _onRealPosition,
          onError: (e) {
            debugLog('📍 [TrackingService] Position stream error: $e');
          },
        );
  }

  void _onRealPosition(Position pos) {
    if (!_isUsableGpsFix(pos)) {
      debugLog(
        '📍 [TrackingService] Ignored unusable GPS fix: '
        '${pos.accuracy.toStringAsFixed(1)} m accuracy',
      );
      return;
    }
    _hasRealFix = true;
    if (_fixes.hasListener) {
      _fixes.add(
        GpsFix(
          lat: pos.latitude,
          lng: pos.longitude,
          accuracyM: pos.accuracy,
          speedMps: pos.speed,
          at: DateTime.now(),
        ),
      );
    }
    // Live marker updates always use the raw GPS fix. Route snapping and
    // smoothing can put the badge beside or behind the driver's true position,
    // which is misleading while viewing the live map.
    currentLat.value = pos.latitude;
    currentLng.value = pos.longitude;
    if (courseIsReal(heading: pos.heading, speedMps: pos.speed)) {
      currentHeading.value = pos.heading;
    }

    // Draws the car from the raw fix (no route snapping), smoothed and kept
    // moving between fixes (LiveCarSmoother).
    unawaited(
      MapCacheService().glideCarToExactLocation(
        LatLng(pos.latitude, pos.longitude),
        // The last real course: a first fix is placed facing it.
        heading: currentHeading.value,
        speedMps: pos.speed,
        accuracyM: pos.accuracy,
      ),
    );

    _checkForRouteDeviation(LatLng(pos.latitude, pos.longitude));

    // Throttle backend posts — GPS fixes can arrive faster than the ride
    // tracking endpoint needs to be hit. Uses the raw fix and runs even for
    // a stationary-noise fix, so passenger-facing tracking never goes fully
    // silent while the driver is stopped.
    final now = DateTime.now();
    if (_lastPostTime == null ||
        now.difference(_lastPostTime!) >= const Duration(seconds: 3)) {
      _lastPostTime = now;
      _postLocation(pos.latitude, pos.longitude, currentHeading.value);
    }

    if (phase.value == 'EN_ROUTE_PICKUP') {
      final remainingToPickup = _distanceToPickup(pos.latitude, pos.longitude);
      isNearPickup.value = remainingToPickup <= nearPickupThresholdMeters;

      if (remainingToPickup <= arrivalThresholdMeters) {
        currentLat.value = _pickupTarget[0];
        currentLng.value = _pickupTarget[1];
        _postLocation(_pickupTarget[0], _pickupTarget[1], currentHeading.value);
        phase.value = 'ARRIVED_PICKUP';
        debugLog(
          '📍 [TrackingService] ✅ Arrived at pickup — waiting for confirmation',
        );
        // Deliberately do NOT cancel _positionSub here — the driver may
        // wait several minutes for the passenger, and the passenger-facing
        // map must not freeze during that window. The stream keeps
        // running; phase is no longer EN_ROUTE_PICKUP so this branch won't
        // re-fire, and startDropoff() -> _beginMovePhase('EN_ROUTE_DROPOFF')
        // cleanly replaces this stream when the next leg begins.
      }
    } else if (phase.value == 'EN_ROUTE_DROPOFF') {
      final remainingToDropoff = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        _dropoffTarget[0],
        _dropoffTarget[1],
      );

      // Passing the final destination with ride stops still ahead (a stop
      // beyond it) is not the end of the trip: completing here ended the
      // GPS stream mid-trip and froze the passenger's map. Like the metrics
      // tick, the leg runs until the stops are done.
      //
      // Reaching the destination only unlocks "Drop Off Complete": the GPS
      // stream, the ride location posts and the route keep running until
      // the driver completes the trip (stopTracking). Ending them here froze
      // the trip whenever the car merely passed within the threshold.
      if (remainingToDropoff <= arrivalThresholdMeters &&
          _pendingStops.isEmpty &&
          !reachedDropoff.value) {
        reachedDropoff.value = true;
        debugLog('📍 [TrackingService] ✅ Reached dropoff — Drop Off unlocked');
      }
    }
  }

  /// Checks the live fix against the drawn route and counts consecutive
  /// fixes past [_deviationThresholdMeters]. Only real driving phases have
  /// a route worth checking against; MapCacheService.distanceOffRoute
  /// returns null when there's none to measure (e.g. between legs).
  void _checkForRouteDeviation(LatLng pos) {
    if (_isRerouting) return;
    // A route fetch is already queued (the last one failed): don't pile
    // reroute requests on top of it — the retry starts from the car's
    // position anyway.
    if (_routeRetry?.isActive ?? false) return;
    if (phase.value != 'EN_ROUTE_PICKUP' && phase.value != 'EN_ROUTE_DROPOFF') {
      _deviationStreak = 0;
      return;
    }
    // Past the end of a route that stops short of the target, driving on
    // towards the pin is not a missed turn: a reroute would only end at the
    // same spot, now behind the car.
    final gap = _endGap;
    if (gap != null &&
        gap.inConnectorZone(RouteEndGap.metresBetween(pos, gap.target))) {
      _deviationStreak = 0;
      return;
    }
    final offRoute = MapCacheService().distanceOffRoute(pos);
    if (offRoute == null) {
      _deviationStreak = 0;
      return;
    }
    if (offRoute >= _deviationThresholdMeters) {
      _deviationStreak++;
    } else {
      _deviationStreak = 0;
    }
    if (_deviationStreak >= _deviationFixesRequired) {
      _deviationStreak = 0;
      // At most one reroute per 15 s: a driver parked off the road (a car park,
      // the pickup apron) is still >45 m from every route OSRM snaps back to the
      // road, which used to trigger a reroute every few fixes — each an OSRM
      // call — until the public server answered 429.
      final last = _lastRerouteAt;
      if (last != null && DateTime.now().difference(last) < _rerouteCooldown) {
        return;
      }
      _lastRerouteAt = DateTime.now();
      unawaited(_rerouteFromCurrentPosition(pos));
    }
  }

  /// A confirmed deviation: re-fetch an OSRM route from the driver's
  /// current position to the current leg's target (same target/waypoints
  /// _onRealPosition already tracks) and replace the old one. Reuses
  /// _drawTrackingRoute exactly as a fresh leg-start would — it already
  /// updates the polyline, refits the camera bounds, updates
  /// routeDistanceKm/routeDurationMin, and re-feeds RouteFollower via
  /// MapCacheService().setRouteForCar(), which re-anchors the car's
  /// progress to its current position — so the car keeps moving smoothly
  /// and simply continues along the new line instead of the old one.
  Future<void> _rerouteFromCurrentPosition(LatLng from) async {
    if (_isRerouting) return;
    _isRerouting = true;
    try {
      final approachingDropoff = phase.value == 'EN_ROUTE_DROPOFF';
      final destination = approachingDropoff
          ? LatLng(_dropoffTarget[0], _dropoffTarget[1])
          : LatLng(_pickupTarget[0], _pickupTarget[1]);
      final waypoints = approachingDropoff
          ? _pendingStops.map((s) => LatLng(s[0], s[1])).toList()
          : null;
      debugLog(
        '📍 [TrackingService] Route deviation confirmed — rerouting from '
        'current position',
      );
      await _drawTrackingRoute(from, waypoints, destination);
    } catch (e) {
      debugLog('📍 [TrackingService] Reroute failed: $e');
    } finally {
      _isRerouting = false;
    }
  }

  /// Simulated mode (dev/testing only) — auto-steps 100 m along the route
  /// every 5 seconds, independent of any real device GPS.
  void _beginSimulatedMove() {
    _moveTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      // Select the active target based on current phase
      final List<double> target = phase.value == 'EN_ROUTE_PICKUP'
          ? _pickupTarget
          : _dropoffTarget;

      final double fromLat = currentLat.value;
      final double fromLng = currentLng.value;
      final double toLat = target[0];
      final double toLng = target[1];

      // Distance remaining to the target
      final double remaining = Geolocator.distanceBetween(
        fromLat,
        fromLng,
        toLat,
        toLng,
      );

      if (remaining <= arrivalThresholdMeters) {
        // ── ARRIVED ──
        currentLat.value = toLat;
        currentLng.value = toLng;
        _postLocation(toLat, toLng, currentHeading.value);

        timer.cancel();
        isTracking.value = false;

        if (phase.value == 'EN_ROUTE_PICKUP') {
          phase.value = 'ARRIVED_PICKUP';
          debugLog(
            '📍 [TrackingService] ✅ Arrived at pickup — waiting for confirmation',
          );
        } else {
          phase.value = 'COMPLETED';
          debugLog('📍 [TrackingService] ✅ Arrived at dropoff — ride complete');
        }
        return;
      }
      // ── STEP 100 m along polyline (or toward target if no route) ──
      double remainingMove = stepMeters;

      if (_routePoints.isNotEmpty &&
          _currentRouteIndex < _routePoints.length - 1) {
        while (remainingMove > 0 &&
            _currentRouteIndex < _routePoints.length - 1) {
          final double p1Lat = currentLat.value;
          final double p1Lng = currentLng.value;
          final p2 = _routePoints[_currentRouteIndex + 1];

          final distToP2 = Geolocator.distanceBetween(
            p1Lat,
            p1Lng,
            p2.latitude,
            p2.longitude,
          );

          if (distToP2 > remainingMove) {
            final fraction = remainingMove / distToP2;
            final nextLat = p1Lat + (p2.latitude - p1Lat) * fraction;
            final nextLng = p1Lng + (p2.longitude - p1Lng) * fraction;
            final heading = _bearing(p1Lat, p1Lng, nextLat, nextLng);

            currentLat.value = nextLat;
            currentLng.value = nextLng;
            currentHeading.value = heading;
            remainingMove = 0;
          } else {
            currentLat.value = p2.latitude;
            currentLng.value = p2.longitude;
            currentHeading.value = _bearing(
              p1Lat,
              p1Lng,
              p2.latitude,
              p2.longitude,
            );
            remainingMove -= distToP2;
            _currentRouteIndex++;
          }
        }
      } else {
        // Fallback: move in a straight line if route points aren't ready or available
        final double fraction = (stepMeters / remaining).clamp(0.0, 1.0);
        final double nextLat = fromLat + (toLat - fromLat) * fraction;
        final double nextLng = fromLng + (toLng - fromLng) * fraction;
        final double heading = _bearing(fromLat, fromLng, nextLat, nextLng);

        currentLat.value = nextLat;
        currentLng.value = nextLng;
        currentHeading.value = heading;
      }

      // Smoothly animate the car icon to the new position
      MapCacheService().animateCarTo(
        LatLng(currentLat.value, currentLng.value),
        currentHeading.value,
      );

      debugLog(
        '📍 [TrackingService] Stepped 100 m → '
        '${currentLat.value.toStringAsFixed(6)}, ${currentLng.value.toStringAsFixed(6)}',
      );

      _postLocation(currentLat.value, currentLng.value, currentHeading.value);
    });
  }

  // ----------------------------------------------------------
  // NETWORK POST
  // ----------------------------------------------------------

  /// Starts a periodic refresh of the live ETA + distance to the current
  /// target (pickup while approaching, dropoff during the ride), computed
  /// from the driver's REAL position — which is now kept fresh by the
  /// continuous GPS stream in _onRealPosition, so this only needs to read
  /// currentLat/currentLng rather than taking its own separate GPS fix
  /// (avoids two independent GPS reads racing each other). Also keeps the
  /// backend's global location store fresh. Header binds to
  /// routeDurationMin/Km.
  void _startLiveMetrics() {
    _metricsTimer?.cancel();
    _refreshLiveMetrics();
    _metricsTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _refreshLiveMetrics(),
    );
  }

  Future<void> _refreshLiveMetrics() async {
    // Cancelling _metricsTimer in _cleanup() (called from startPickup() for
    // the NEXT ride) does not abort an HTTP call already in flight from THIS
    // tick. Without this, that old response can land after the new ride's
    // own metrics and overwrite them with a stale/unrelated distance — e.g.
    // showing the previous ride's ETA under the new one. Stamp the ride this
    // tick was fetched for and drop the result if a different ride is
    // current by the time it arrives.
    final requestRideId = _rideId;
    try {
      final lat = currentLat.value;
      final lng = currentLng.value;
      if (lat == 0 && lng == 0) return;

      _postGlobalLocation(lat, lng);

      // With ride stops still ahead, the figures below go straight to the final
      // drop-off and would overwrite the route's stop-aware distance/ETA with
      // a shorter, wrong one. The drawn route's numbers stand.
      if (phase.value == 'EN_ROUTE_DROPOFF' && _pendingStops.isNotEmpty) {
        final len = MapCacheService().carRouteLength;
        if (len > 0 && _routeMin0 > 0) {
          final left = (len - MapCacheService().carRouteProgress).clamp(
            0.0,
            len,
          );
          routeDistanceKm.value = _leftToTargetM(left) / 1000.0;
          routeDurationMin.value = (_routeMin0 * left / len).ceil();
        }
        return;
      }

      // The driver-rides live endpoint is the source of truth for the
      // passenger-facing route metrics. Keep OSRM below as a fallback for
      // older backend deployments that do not expose this endpoint yet.
      final liveMetricsLoaded = await _loadBackendLiveMetrics(requestRideId);
      if (liveMetricsLoaded) return;
      if (_rideId != requestRideId) return;

      // Target: pickup while approaching, dropoff once the ride is in progress.
      final approaching = phase.value != 'EN_ROUTE_DROPOFF';
      final tLat = approaching ? _pickupTarget[0] : _dropoffTarget[0];
      final tLng = approaching ? _pickupTarget[1] : _dropoffTarget[1];
      if (tLat == 0 && tLng == 0) return;

      final routeLength = MapCacheService().carRouteLength;
      if (routeLength > 0 && _routeMin0 > 0) {
        final left = (routeLength - MapCacheService().carRouteProgress).clamp(
          0.0,
          routeLength,
        );
        routeDistanceKm.value = _leftToTargetM(left) / 1000.0;
        routeDurationMin.value = (_routeMin0 * left / routeLength).ceil();
        return;
      }

      final r = await RoadRoutes.osrmFigures(
        LatLng(lat, lng),
        LatLng(tLat, tLng),
      );
      if (_rideId != requestRideId || r == null) return;
      routeDistanceKm.value = r.distanceM / 1000.0;
      routeDurationMin.value = (r.durationS / 60).round();
    } catch (e) {
      // ignore: avoid_print
      debugLog('📍 [TrackingService] live-metrics error: $e');
    }
  }

  Future<bool> _loadBackendLiveMetrics(String requestRideId) async {
    if (requestRideId.isEmpty) return false;
    try {
      final auth = Get.find<AuthController>();
      final token = auth.token.value;
      if (token.isEmpty) return false;

      final response = await http
          .get(
            Uri.parse(ApiConstants.driverLiveRideEndpoint(requestRideId)),
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return false;
      if (_rideId != requestRideId) return true; // superseded; drop silently

      final decoded = json.decode(response.body);
      final body = decoded is Map ? decoded : const <String, dynamic>{};
      final root = body['data'] is Map
          ? body['data'] as Map
          : body['live'] is Map
          ? body['live'] as Map
          : body;
      if (FeatureFlags.atDestinationPrompt) {
        nearDestination.value = parseNearDestination(root, body);
      }
      final eta = root['eta'] is Map
          ? root['eta'] as Map
          : body['eta'] is Map
          ? body['eta'] as Map
          : null;
      if (eta == null) return false;
      final minutes = _number(eta['minutes']);
      final distanceKm = _number(eta['distance_km'] ?? eta['distanceKm']);
      if (minutes == null && distanceKm == null) return false;
      if (minutes != null) routeDurationMin.value = minutes.round();
      if (distanceKm != null) routeDistanceKm.value = distanceKm;
      return true;
    } catch (e) {
      debugLog('📍 [TrackingService] backend live-metrics error: $e');
      return false;
    }
  }

  double? _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  /// POST /tracking/driver-location {lat,lng} — global driver-location store.
  Future<void> _postGlobalLocation(double lat, double lng) async {
    // Never report a placeholder position as the driver's location.
    if (!_hasRealFix) return;
    try {
      String token = '';
      try {
        token = Get.find<AuthController>().token.value;
      } catch (_) {}
      if (token.isEmpty) {
        token = await SessionSecrets.read(SessionSecrets.accessToken);
      }
      if (token.isEmpty) return;
      await http.post(
        Uri.parse(ApiConstants.trackingDriverLocationEndpoint),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'lat': lat, 'lng': lng}),
      );
    } catch (_) {}
  }

  Future<void> _postLocation(double lat, double lng, double heading) async {
    if (_rideId.isEmpty) {
      debugLog('📍 [TrackingService] Skipped — rideId is empty');
      return;
    }

    // Phase 1 offline layer: while offline (or while saved posts are still
    // replaying, so a newer one never overtakes them) the post is saved and
    // replayed in order. Off: this branch never runs.
    if (OfflineLayer.shouldBufferLocation) {
      OfflineActionQueue.I.enqueueLocation(
        _rideId,
        lat,
        lng,
        (heading >= 0 && heading <= 360 && !heading.isNaN) ? heading : null,
      );
      return;
    }

    // Resolve token & driver_id: AuthController first, SharedPreferences as fallback
    String token = '';
    String driverId = '';
    try {
      final auth = Get.find<AuthController>();
      token = auth.token.value;
      driverId = auth.userId.value;
    } catch (_) {}

    if (token.isEmpty || driverId.isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      if (token.isEmpty) {
        token = await SessionSecrets.read(SessionSecrets.accessToken);
      }
      if (driverId.isEmpty) {
        driverId = prefs.getString('user_id') ?? '';
      }
      if (token.isNotEmpty || driverId.isNotEmpty) {
        debugLog(
          '📍 [TrackingService] ⚠️ Used SharedPreferences fallback '
          '(token: ${token.isNotEmpty}, driverId: ${driverId.isNotEmpty})',
        );
      }
    }

    if (token.isEmpty) {
      debugLog(
        '📍 [TrackingService] ❌ No token — aborting POST (re-login required)',
      );
      return;
    }

    if (driverId.isEmpty) {
      debugLog('📍 [TrackingService] ❌ No driver_id — aborting POST');
      return;
    }

    final url = Uri.parse(ApiConstants.driverLocationEndpoint(_rideId));
    // A bearing is only meaningful in 0..360. Anything else (notably Geolocator's
    // -1 "no compass fix" sentinel) is sent as null rather than as a bogus
    // bearing, so the backend can tell "unknown" from "pointing north".
    final double? bearing = (heading >= 0 && heading <= 360 && !heading.isNaN)
        ? heading
        : null;
    try {
      final payload = jsonEncode({'lat': lat, 'lng': lng, 'heading': bearing});
      Map<String, String> headers(String t) => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': 'Bearer $t',
      };
      var response = await http
          .post(url, headers: headers(token), body: payload)
          .timeout(const Duration(seconds: 10));
      // The access token expires mid-ride (polling, which used to refresh
      // it, is paused during a ride): refresh once and resend, or the
      // passenger's map freezes until the driver taps something.
      if (response.statusCode == 401 && Get.isRegistered<AuthController>()) {
        final auth = Get.find<AuthController>();
        if (await auth.refreshToken()) {
          response = await http
              .post(url, headers: headers(auth.token.value), body: payload)
              .timeout(const Duration(seconds: 10));
        }
      }
      debugLog(
        '📍 [TrackingService] POST ${response.statusCode} → '
        'driver=$driverId, $lat, $lng, '
        'hdg: ${bearing == null ? "null (no fix)" : "${bearing.toStringAsFixed(1)}°"}',
      );
      if (response.statusCode != 200) {
        debugLog('📍 [TrackingService] Response body: ${response.body}');
      }
    } catch (e) {
      debugLog('📍 [TrackingService] Transmission error: $e');
      if (FeatureFlags.offlineActionQueue) {
        OfflineLayer.reportNetworkFailure();
        OfflineActionQueue.I.enqueueLocation(_rideId, lat, lng, bearing);
      }
    }
  }

  // ----------------------------------------------------------
  // HELPERS
  // ----------------------------------------------------------

  void _cleanup() {
    // A preview still open when the leg changes keeps its highlighted
    // option for the redraw of the same leg (no event: nothing was chosen).
    final open = routeChoice.value;
    if (open != null) _legChoice = open.selected;
    _closeRouteChoice();
    _moveTimer?.cancel();
    _moveTimer = null;
    _positionSub?.cancel();
    _positionSub = null;
    _metricsTimer?.cancel();
    _metricsTimer = null;
    _routeRetry?.cancel();
    _routeRetry = null;
    _routeRetries = 0;
    _routeEpoch++;
    nearDestination.value = null;
    _trafficTimer?.cancel();
    _trafficTimer = null;
    _trafficEpoch++;
    _traffic = null;
    _fullLevels = null;
    SharedRouteSync.I.cancelPending();
    _stopFlowAnimation();
    // The car marker is driven by its own ticker in MapCacheService; without
    // this it keeps easing toward a stale target after tracking has stopped.
    MapCacheService().stopCarAnimation();
  }

  /// Draws the route as the passenger app does: a dark casing under a core that
  /// runs light (at the car) to deeper indigo (at the destination), in short
  /// opaque runs (see [RouteGradient]). No translucent glow and no crawling
  /// dashes — those read as glare and re-sent three polylines eight times a
  /// second.
  ///
  /// [fullPoints] is only a fallback: normally this renders the route
  /// trimmed to whatever's still ahead of the car's current animated
  /// position (MapCacheService.remainingCarRoutePoints(), which reads the
  /// same RouteFollower the marker itself glides along — so this always
  /// matches what's on screen), so the travelled stretch behind the car
  /// disappears as it advances. This re-slices the SAME OSRM-derived
  /// points already fetched for this route; it never re-fetches or
  /// straight-lines anything.
  ///
  /// Unless [force]d (a new route), nothing is sent when the car hasn't moved
  /// since the last push.
  void _pushRoutePolylines(List<LatLng> fullPoints, {bool force = false}) {
    final trimmed = MapCacheService().remainingCarRoutePoints();
    final points = (trimmed != null && trimmed.length >= 2)
        ? trimmed
        : fullPoints;
    if (points.length < 2) return;
    if (!force &&
        _lastPushedHead == points.first &&
        _lastPushedLen == points.length) {
      return;
    }
    _lastPushedHead = points.first;
    _lastPushedLen = points.length;
    // Traffic levels are per segment of the full route; the trimmed line is
    // its tail (the car's position + every vertex still ahead).
    List<TrafficLevel>? levels;
    final full = _fullLevels;
    if (full != null && points.length - 1 <= full.length) {
      levels = full.sublist(full.length - (points.length - 1));
    }
    final lines = {
      ...RouteGradient.build('tracking_route', points, traffic: levels),
    };
    final alt = _altPoints;
    if (alt != null && alt.length >= 2) {
      // The other option of the open preview, dimmed, under the route.
      lines.add(
        Polyline(
          polylineId: const PolylineId('tracking_route_alt'),
          points: alt,
          color: const Color(0x8C9AA3C7),
          width: 6,
          zIndex: 1,
          patterns: [PatternItem.dash(18), PatternItem.gap(10)],
        ),
      );
    }
    final gap = _endGap;
    if (gap != null) {
      // The road route stops short of the drop-off: a short dashed line on
      // to the pin, so the line never just ends mid-way.
      lines.add(
        Polyline(
          polylineId: const PolylineId(endConnectorId),
          points: gap.connector,
          color: RidenColors.routeCoreEnd,
          width: 5,
          zIndex: 3,
          patterns: [PatternItem.dash(10), PatternItem.gap(8)],
        ),
      );
    }
    MapCacheService().updatePolylines(lines);
  }

  /// Re-trims the route to the car's position four times a second; the push
  /// itself is skipped while the car hasn't moved.
  void _startFlowAnimation() {
    _flowTimer?.cancel();
    _flowTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_routePoints.length < 2) return;
      _pushRoutePolylines(_routePoints);
      _updateGuidance();
    });
  }

  /// Fetches Google's traffic for the road ahead and colours the line with it;
  /// refreshed every two minutes while the leg is being driven. When stops are
  /// pending only the stretch to the next stop is covered. Any failure leaves
  /// the line as it is.
  void _scheduleTraffic(
    LatLng origin,
    List<LatLng>? waypoints,
    LatLng destination,
  ) {
    _trafficTimer?.cancel();
    final target = (waypoints != null && waypoints.isNotEmpty)
        ? waypoints.first
        : destination;
    final epoch = ++_trafficEpoch;
    Future<void> fetch(LatLng from) async {
      try {
        final uri = Uri.parse(ApiConstants.driverRouteTrafficEndpoint).replace(
          queryParameters: {
            'from_lat': from.latitude.toStringAsFixed(6),
            'from_lng': from.longitude.toStringAsFixed(6),
            'to_lat': target.latitude.toStringAsFixed(6),
            'to_lng': target.longitude.toStringAsFixed(6),
          },
        );
        final res = await authedGet(uri, timeout: const Duration(seconds: 10));
        if (epoch != _trafficEpoch) return;
        if (res.statusCode != 200) return;
        final body = json.decode(res.body);
        if (body is! Map<String, dynamic>) return;
        final t = RouteTraffic.fromJson(body);
        if (epoch != _trafficEpoch) return;
        _traffic = t;
        _fullLevels = t?.levelsFor(_routePoints);
        _pushRoutePolylines(_routePoints, force: true);
      } catch (e) {
        debugPrint('📍 [TrackingService] traffic fetch failed: $e');
      }
    }

    fetch(origin);
    _trafficTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      final here = _bestKnownPosition();
      if (here != null) fetch(here);
    });
  }

  /// Next manoeuvre for the banner, and the voice prompt when one is due.
  void _updateGuidance() {
    if (!guidance.hasRoute) {
      if (nav.value != null) nav.value = null;
      return;
    }
    final straight = _straightToEndTarget();
    final st = guidance.stateAt(
      MapCacheService().carRouteProgress,
      straightToTargetM: straight,
    );
    final cur = nav.value;
    // Only republish when it would look different (banner rounds to 10 m).
    if (st == null) {
      if (cur != null) nav.value = null;
    } else if (cur == null ||
        cur.index != st.index ||
        (cur.distanceM - st.distanceM).abs() >= 5) {
      nav.value = st;
    }
    if (st == null || !navVoice.value || !isTracking.value) return;
    // Quiet while the route preview is asking.
    if (routeChoice.value != null) return;
    final say = guidance.announcement(
      st,
      arrivalAllowed: RouteEndGap.arrivalAllowed(
        gapM: _endGap?.meters,
        straightToTargetM: straight ?? double.infinity,
        radiusM: arrivalThresholdMeters,
      ),
    );
    if (say != null) unawaited(TtsService().speak(say));
  }

  /// Straight-line metres from the car to the target the drawn route ends
  /// short of; null when it does not end short, or with no position.
  double? _straightToEndTarget() {
    final gap = _endGap;
    if (gap == null) return null;
    if (currentLat.value == 0 && currentLng.value == 0) return null;
    return RouteEndGap.metresBetween(
      LatLng(currentLat.value, currentLng.value),
      gap.target,
    );
  }

  /// [routeLeftM] of the drawn line, plus the connector still to drive when
  /// the line ends short of the target.
  double _leftToTargetM(double routeLeftM) {
    final gap = _endGap;
    if (gap == null) return routeLeftM;
    return gap.remainingM(
      routeLeftM: routeLeftM,
      straightToTargetM: _straightToEndTarget() ?? gap.meters,
    );
  }

  void _stopFlowAnimation() {
    _flowTimer?.cancel();
    _flowTimer = null;
    _lastPushedHead = null;
    _lastPushedLen = 0;
    _endGap = null;
    guidance.clear();
    nav.value = null;
  }

  /// Compass bearing (degrees, 0–360) from point 1 → point 2.
  double _bearing(double lat1, double lon1, double lat2, double lon2) {
    final dLon = lon2 - lon1;
    final y = sin(dLon) * cos(lat2);
    final x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon);
    return (atan2(y, x) * 180 / pi + 360) % 360;
  }

  // ----------------------------------------------------------
  // ROUTING & POLYLINES
  // ----------------------------------------------------------

  /// Fetches the SAME leg again (same destination and stops, from where the
  /// car is now) after 3, 6, 12, 20, 30, 45 s and then every minute, for as
  /// long as a leg is active. It never gives up: with no route there is no
  /// deviation check either, so nothing else would bring the line back — but
  /// it backs off, because the public OSRM server answers an outage with 429s.
  /// Any newer draw, leg change or stopTracking cancels it.
  void _scheduleRouteRetry(LatLng destination, List<LatLng>? waypoints) {
    _routeRetry?.cancel();
    // A destination of 0,0 means "no ride loaded" (e.g. a cold resume): there
    // is nothing to route to.
    if (destination.latitude == 0 && destination.longitude == 0) return;
    final secs = const [3, 6, 12, 20, 30, 45, 60][min(_routeRetries, 6)];
    _routeRetries++;
    _routeRetry = Timer(Duration(seconds: secs), () {
      // Phase, not isTracking: after arrival the stream is stopped and
      // isTracking is false, but the next leg's preview line still needs this.
      final p = phase.value;
      if (p == 'IDLE' || p == 'COMPLETED') return;
      final lat = currentLat.value, lng = currentLng.value;
      if (lat == 0 && lng == 0) {
        _scheduleRouteRetry(destination, waypoints);
        return;
      }
      _drawTrackingRoute(LatLng(lat, lng), waypoints, destination);
    });
  }

  static String _legKey(LatLng destination, List<LatLng>? waypoints) =>
      '${destination.latitude},${destination.longitude};'
      '${(waypoints ?? const <LatLng>[]).map((w) => '${w.latitude},${w.longitude}').join('|')}';

  Future<void> _drawTrackingRoute(
    LatLng origin,
    List<LatLng>? waypoints,
    LatLng destination, {
    bool refit = false,
  }) async {
    final epoch = ++_routeEpoch;
    _routeRetry?.cancel(); // this draw supersedes any pending retry
    final legKey = _legKey(destination, waypoints);
    final wps = waypoints ?? const <LatLng>[];
    // Mapbox first, our own OSRM deployment as the fallback (RoadRoutes):
    // Mapbox's road network covers markets our OSRM deployment may lack.
    Future<RouteOptions?> ask({required bool bounded}) => RoadRoutes.fetch(
      origin: origin,
      waypoints: wps,
      destination: destination,
      heading: _routingHeading(),
      isStale: () => epoch != _routeEpoch,
      destinationRadiusM: bounded ? RouteEndGap.retryRadiusM : null,
      relaxDestination: bounded,
    );
    final bounded = _boundedEndKey == legKey;
    var options = await ask(bounded: bounded);
    if (bounded && options == null && epoch == _routeEpoch) {
      options = await ask(bounded: false);
    }

    // A newer draw, a leg change or stopTracking happened while routing was
    // answering: this result is for a leg that is no longer current.
    if (epoch != _routeEpoch) return;

    // The route ends far short of the target (the road network stops at a
    // service road, the curb is on the far side): ask ONCE more with the
    // last point held near the target, from either side, and keep that
    // answer when it ends nearer.
    if (options != null && !bounded && _endRetryKey != legKey) {
      final gap = RouteEndGap.measure(options.fastest.points, destination);
      if (gap != null && gap.worthRetry) {
        _endRetryKey = legKey;
        final retry = await ask(bounded: true);
        if (epoch != _routeEpoch) return;
        final retryGap = retry == null
            ? null
            : RouteEndGap.measure(retry.fastest.points, destination);
        if (retry != null && RouteEndGap.better(retryGap, gap)) {
          options = retry;
          _boundedEndKey = legKey;
        }
        debugLog(
          '📍 [TrackingService] route ended ${gap.meters.round()} m short; '
          'bounded retry ${retryGap?.meters.round() ?? '-'} m',
        );
      }
    }

    // No road route (Mapbox and our OSRM deployment both had nothing): draw
    // nothing new. A straight line between the stops runs through buildings,
    // and the car used to glide along it with an invented 30 km/h ETA.
    if (options == null) {
      debugLog('📍 [TrackingService] No route available — will retry.');
      if (_routeKey != legKey) {
        // The line on the map (if any) belongs to another destination — drop
        // it and its numbers rather than show them for this leg.
        _routePoints = [];
        _currentRouteIndex = 0;
        MapCacheService().setRouteForCar(const []);
        MapCacheService().updatePolylines({});
        _stopFlowAnimation();
        routeDistanceKm.value = 0;
        routeDurationMin.value = 0;
        _routeKey = null;
        // The traffic that went with that line goes too.
        _trafficTimer?.cancel();
        _trafficTimer = null;
        _trafficEpoch++;
        _traffic = null;
        _fullLevels = null;
        guidance.clear();
        nav.value = null;
      }
      // Say so — a blank map with no word was the whole failure message. Once
      // per leg; the retries (and the line coming back) are silent.
      if (_warnedRouteKey != legKey) {
        _warnedRouteKey = legKey;
        RidenSnackbar.warning(
          title: 'Route unavailable',
          message: "Couldn't load directions. Retrying…",
        );
      }
      // else: a refresh of the same leg failed — the line already shown is
      // still a real road route, so it stays until a retry replaces it.
      _scheduleRouteRetry(destination, waypoints);
      return;
    }
    // A different destination/stops than the line that was on the map: a new
    // leg. A reroute or the GPS refine of the same leg is not.
    final newLeg = _routeKey != legKey;
    if (newLeg) _legChoice = null;
    _routeKey = legKey;
    _routeRetries = 0;
    _warnedRouteKey = null;
    _lastLeg = (origin: origin, waypoints: waypoints, destination: destination);

    // The pickup leg ends at OSRM's routable point for the pickup: navigate
    // (and judge arrival) there too, when it is close to the rider's pin.
    if (wps.isEmpty &&
        destination.latitude == _pickupTarget[0] &&
        destination.longitude == _pickupTarget[1]) {
      final snap = options.snappedTarget;
      _pickupNav =
          (snap != null &&
              Geolocator.distanceBetween(
                    snap.latitude,
                    snap.longitude,
                    _pickupTarget[0],
                    _pickupTarget[1],
                  ) <=
                  _pickupSnapMaxM)
          ? snap
          : null;
    }

    // A preview still up for another leg (the rider changed the
    // destination meanwhile) is no longer the question.
    if (routeChoice.value != null && routeChoice.value!.legKey != legKey) {
      _closeRouteChoice();
    }
    final open = routeChoice.value;
    final promptOpen = open != null;
    final decision = RouteChoicePlanner.decide(
      options: options,
      newLeg: newLeg,
      promptOpen: promptOpen,
      promptSelected: open?.selected,
      legChoice: _legChoice,
      remembered: RouteChoiceMemory.last,
    );
    switch (decision.prompt) {
      case PromptAction.open:
        _openRouteChoice(
          RouteChoicePrompt(
            legKey: legKey,
            options: options,
            selected: decision.option,
          ),
        );
      case PromptAction.refresh:
        routeChoice.value = open!.copyWith(options: options);
      case PromptAction.close:
        _closeRouteChoice();
      case PromptAction.none:
        break;
    }
    _drawnOption = options.offerChoice ? decision.option : RouteOption.fastest;
    _altPoints = routeChoice.value == null
        ? null
        : options
              .routeFor(
                _drawnOption == RouteOption.fastest
                    ? RouteOption.avoidUturn
                    : RouteOption.fastest,
              )
              .points;

    _applyRoute(
      options.routeFor(decision.option),
      origin: origin,
      waypoints: waypoints,
      destination: destination,
      newLeg: newLeg,
      refit: refit,
    );
  }

  /// Tests: draw a pickup leg for [rideId] without the GPS / marker set-up
  /// of [startPickup].
  @visibleForTesting
  Future<void> debugDrawPickupLeg(
    String rideId,
    LatLng origin,
    LatLng pickup,
  ) async {
    _rideId = rideId;
    _pickupTarget = [pickup.latitude, pickup.longitude];
    phase.value = 'EN_ROUTE_PICKUP';
    await _drawTrackingRoute(origin, null, pickup);
  }

  @visibleForTesting
  void debugSetCurrentPosition(LatLng point, {bool hasRealFix = true}) {
    currentLat.value = point.latitude;
    currentLng.value = point.longitude;
    _hasRealFix = hasRealFix;
  }

  @visibleForTesting
  Future<void> debugRefreshLiveMetrics({
    required String rideId,
    required LatLng position,
    required LatLng target,
  }) async {
    _rideId = rideId;
    currentLat.value = position.latitude;
    currentLng.value = position.longitude;
    _pickupTarget = [target.latitude, target.longitude];
    phase.value = 'EN_ROUTE_PICKUP';
    await _refreshLiveMetrics();
  }

  /// The routable pickup point the car is sent to (tests).
  @visibleForTesting
  LatLng? get debugPickupNav => _pickupNav;

  /// The drawn route's shortfall to its target, or null (tests).
  @visibleForTesting
  RouteEndGap? get debugEndGap => _endGap;

  /// Tests: draw a drop-off leg for [rideId] without the GPS / marker
  /// set-up of [startDropoff].
  @visibleForTesting
  Future<void> debugDrawDropoffLeg(
    String rideId,
    LatLng origin,
    LatLng dropoff,
  ) async {
    _rideId = rideId;
    _dropoffTarget = [dropoff.latitude, dropoff.longitude];
    phase.value = 'EN_ROUTE_DROPOFF';
    await _drawTrackingRoute(origin, null, dropoff);
  }

  /// The id of the dashed connector from a short route's end to the pin.
  static const String endConnectorId = 'tracking_route_end';

  /// The car's direction for the route request (shared position stream;
  /// null while it is not really moving).
  double? _routingHeading() {
    try {
      if (Get.isRegistered<LocationController>()) {
        final lc = Get.find<LocationController>();
        return RoutingHeading.pick(lc.currentPosition, lc.lastMovingFix);
      }
    } catch (_) {}
    return null;
  }

  /// Distance to the pickup: the rider's pin, or the routable curb point the
  /// route ends at, whichever is nearer (a pin inside a building could
  /// otherwise never be reached by the car).
  double _distanceToPickup(double lat, double lng) {
    final pin = Geolocator.distanceBetween(
      lat,
      lng,
      _pickupTarget[0],
      _pickupTarget[1],
    );
    final nav = _pickupNav;
    if (nav == null) return pin;
    return min(
      pin,
      Geolocator.distanceBetween(lat, lng, nav.latitude, nav.longitude),
    );
  }

  void _openRouteChoice(RouteChoicePrompt prompt) {
    _choiceTimer?.cancel();
    routeChoice.value = prompt;
    _choiceTimer = Timer(routeChoiceTimeout, () {
      final p = routeChoice.value;
      if (p != null) chooseRoute(p.selected, auto: true);
    });
  }

  void _closeRouteChoice() {
    _choiceTimer?.cancel();
    _choiceTimer = null;
    if (routeChoice.value != null) routeChoice.value = null;
    _altPoints = null;
  }

  /// The driver picked a route on the preview (or it applied its highlighted
  /// option by itself, [auto]). Draws that route, remembers a tapped choice
  /// for the rest of the session, and logs the choice on the ride
  /// (best-effort; enums and minutes only).
  void chooseRoute(RouteOption option, {bool auto = false}) {
    final p = routeChoice.value;
    if (p == null) return;
    _closeRouteChoice();
    _legChoice = option;
    if (!auto) RouteChoiceMemory.remember(option);
    final leg = _lastLeg;
    if (option != _drawnOption && leg != null && _routeKey == p.legKey) {
      _drawnOption = option;
      _applyRoute(
        p.options.routeFor(option),
        origin: leg.origin,
        waypoints: leg.waypoints,
        destination: leg.destination,
        newLeg: false,
        refit: false,
      );
    } else if (_routePoints.length >= 2) {
      _pushRoutePolylines(_routePoints, force: true); // drop the dimmed line
    }
    unawaited(
      RouteOptionLog.post(
        _rideId,
        option: option,
        uturnRequired: p.options.uturnRequired,
        extraMinutes: p.options.extraMinutes ?? 0,
      ),
    );
  }

  /// The rider sees the same line (SharedRouteSync: flag-gated, throttled,
  /// fire-and-forget).
  void _shareRoute(
    RouteAlternative alt,
    List<LatLng> points,
    List<LatLng>? waypoints,
    LatLng destination,
  ) {
    if (phase.value == 'IDLE' || phase.value == 'COMPLETED') return;
    final toPickup =
        (waypoints == null || waypoints.isEmpty) &&
        destination.latitude == _pickupTarget[0] &&
        destination.longitude == _pickupTarget[1];
    try {
      SharedRouteSync.I.routeDrawn(
        rideId: _rideId,
        leg: toPickup ? SharedRouteLeg.toPickup : SharedRouteLeg.toDropoff,
        routeKey: _routeKey ?? '',
        points: points,
        distanceM: alt.distanceM,
        durationS: alt.durationS,
        congestion: alt.congestion,
        source: alt.source,
      );
    } catch (e) {
      debugPrint('📍 [TrackingService] shared route skipped (${e.runtimeType})');
    }
  }

  /// Puts [alt] on the map as the leg's route: line, car follower, numbers,
  /// traffic and turn-by-turn.
  void _applyRoute(
    RouteAlternative alt, {
    required LatLng origin,
    required List<LatLng>? waypoints,
    required LatLng destination,
    required bool newLeg,
    required bool refit,
  }) {
    final points = alt.points;
    // The manoeuvres for turn-by-turn. This leg ends at the pickup or,
    // later, at the destination (earlier legs of a multi-stop ride end
    // at a stop).
    final navSteps = NavGuidance.parseOsrm(
      alt.route,
      lastLegLabel: phase.value == 'EN_ROUTE_PICKUP' ? 'pickup' : 'destination',
    );
    // OSRM always returns distance in metres and duration in seconds.
    final double distanceKm = alt.distanceM / 1000.0;
    final int durationMin = alt.durationS ~/ 60;

    // Where the line ends short of the real target, the connector to it is
    // drawn and the distance / arrival aim at the target (RouteEndGap).
    final gap = RouteEndGap.measure(points, destination);
    _endGap = (gap != null && gap.isShort) ? gap : null;

    // Live ETA + distance for this leg (to the real target).
    routeDistanceKm.value = distanceKm + (_endGap?.meters ?? 0) / 1000.0;
    routeDurationMin.value = durationMin;
    _routeMin0 = durationMin.toDouble();

    _routePoints = points;
    _currentRouteIndex = 0;
    // Feed the car-follower so the marker glides exactly along this line.
    MapCacheService().setRouteForCar(points);

    // Traffic: Mapbox's own congestion on this very line when it has it;
    // otherwise (OSRM) Google's, matched onto it — a new leg starts clean, a
    // redraw of the same leg re-maps what is known onto the new points.
    final own = alt.congestion;
    if (own != null) {
      _trafficTimer?.cancel();
      _trafficTimer = null;
      _trafficEpoch++;
      _traffic = null;
      _fullLevels = RouteCongestion.levels(own);
    } else {
      if (newLeg) _traffic = null;
      _fullLevels = _traffic?.levelsFor(points);
    }
    _pushRoutePolylines(points, force: true);
    _startFlowAnimation();
    if (own == null) _scheduleTraffic(origin, waypoints, destination);
    _shareRoute(alt, points, waypoints, destination);

    // Turn-by-turn on the new route (the follower's length is the polyline's).
    guidance.setRoute(
      navSteps,
      routeLengthM: MapCacheService().carRouteLength,
      endGapM: _endGap?.meters ?? 0,
    );
    _updateGuidance();

    // Calculate bounds to fit the whole route
    double minLat = points[0].latitude;
    double maxLat = points[0].latitude;
    double minLng = points[0].longitude;
    double maxLng = points[0].longitude;

    for (var p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }

    // Frame the whole route only for a NEW leg. A reroute or the GPS refine
    // redraws the same leg, and fitting again re-zoomed the map to the overview
    // in the middle of the drive (and in free mode nothing stopped it).
    if (!newLeg && !refit) return;
    MapCacheService().fitBounds(
      LatLngBounds(
        southwest: LatLng(minLat, minLng),
        northeast: LatLng(maxLat, maxLng),
      ),
    );
  }
}
