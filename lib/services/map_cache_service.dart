import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/map/live_car_smoother.dart';
import 'package:riden_driver_app/map/route_car_lock.dart';
import 'package:riden_driver_app/map/riden_map.dart';
import 'package:riden_driver_app/services/route_follower.dart';
import 'package:riden_driver_app/theme/theme_controller.dart';
import 'package:riden_driver_app/utils/map_markers.dart';
import 'package:riden_driver_app/utils/nav_camera_motion.dart';
import 'package:riden_driver_app/utils/nav_zoom.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

/// What the map camera is doing — the same states as Google Maps'
/// my-location button, with or without a route:
///
///  • [free]: the driver moved the map; nothing follows the car.
///  • [follow]: the camera tracks the car with north up. During a ride this
///    is the flat, north-up navigation view.
///  • [followHeading]: the camera tracks the car with the direction of travel
///    up. Off-ride that is Google's compass mode (flat); during a ride it is
///    the tilted driving view with the car in the lower third.
enum CarCameraMode { free, follow, followHeading }

class MapCacheService extends ChangeNotifier {
  static final MapCacheService _instance = MapCacheService._internal();
  factory MapCacheService() => _instance;
  MapCacheService._internal() {
    MapMarkers.preload();
  }

  LatLng? _cachedLocation;
  Set<Marker> _cachedMarkers = {};
  Set<Polyline> _cachedPolylines = {};
  final Set<Circle> _cachedCircles = {};
  bool _isLocationInitialized = false;
  RidenMapController? _mapController;
  // Google Maps opens already following you; only a drag frees the map.
  CarCameraMode _cameraMode = CarCameraMode.follow;
  bool _carTrackingActive = false;
  // Navigating to a place off-ride (demand map): the same driving view.
  bool _placeNavDriving = false;
  double _mapSheetExtent = 0;

  /// The tilted, heading-up driving view applies: a ride, or navigation to
  /// a place.
  bool get _drivingView => _carTrackingActive || _placeNavDriving;

  bool get _followCarCamera => _cameraMode != CarCameraMode.free;

  LatLng? get cachedLocation => _cachedLocation;
  Set<Marker> get cachedMarkers => _cachedMarkers;
  Set<Polyline> get cachedPolylines => _cachedPolylines;
  Set<Circle> get cachedCircles => _cachedCircles;

  /// The map's light preset follows the app theme: the dark theme shows the
  /// style's night preset (it used to load a dark Google map style).
  bool get isNightMap => _isDarkTheme;
  bool get isLocationInitialized => _isLocationInitialized;
  bool get isFollowingCarCamera => _followCarCamera;
  CarCameraMode get cameraMode => _cameraMode;
  bool get isCarTrackingActive => _carTrackingActive;
  double get mapSheetExtent => _mapSheetExtent;

  void setController(RidenMapController controller) {
    if (!identical(controller, _mapController)) {
      _multiTouch = false; // a gesture on the old map cannot finish
      // A new map (the home screen rebuilt) starts at its own initial camera:
      // swing into the current mode again, and forget the old map's camera.
      _navCamEngaged = false;
      cameraView.value = (bearing: 0, tilt: 0);
    }
    _mapController = controller;
  }

  /// Called when a map widget goes away, so no camera move is sent to a
  /// disposed map (each would throw, on every 50 ms car tick).
  void clearController(RidenMapController? controller) {
    if (controller != null && identical(controller, _mapController)) {
      _mapController = null;
    }
  }

  /// Hold the follow camera still briefly, e.g. while a double-tap zoom
  /// animates, so the per-tick move doesn't cancel it; the next tick then
  /// follows at the zoom the driver picked.
  void holdCamera(Duration d) {
    final until = DateTime.now().add(d);
    final hold = _navCamHoldUntil;
    if (hold == null || until.isAfter(hold)) _navCamHoldUntil = until;
    // During a ride the camera's zoom is its own (speed-based) value, so it
    // must pick up the gesture's zoom when the hold ends.
    if (_carTrackingActive) _adoptZoomAfterHold = true;
  }

  bool _adoptZoomAfterHold = false;

  /// Enables or disables the automatic camera. A manual pan must win over GPS
  /// updates until the driver taps recenter. Turning it on keeps whichever
  /// follow mode the driver picked; from [CarCameraMode.free] it starts the
  /// driving view during a ride and north-up following otherwise.
  ///
  /// [byUser] is the driver taking the map over with a finger: unlike the app's
  /// own moves it starts the auto-recenter countdown (see [userTouchedMap]).
  void setFollowCarCamera(bool follow, {bool byUser = false}) {
    if (!follow) {
      _previewFree = false;
      _previewTimer?.cancel();
      _setCameraMode(CarCameraMode.free);
      if (byUser) _scheduleAutoRecenter();
    } else if (_cameraMode == CarCameraMode.free) {
      _setCameraMode(
        _drivingView ? CarCameraMode.followHeading : CarCameraMode.follow,
      );
    }
  }

  /// Navigation to a place (demand map) started or ended: the driving view
  /// (heading-up, pitched by speed, road ahead) on or off.
  void setNavigationDrivingView(bool on) {
    if (_placeNavDriving == on) return;
    _placeNavDriving = on;
    if (on) _navZoomCalc.reset(speedMps: _zoomSpeed);
  }

  // ── Giving the map back ────────────────────────────────────────────────
  //
  // Two things free the camera: the driver dragging the map, and (off-ride) a
  // ride request's route preview. Nothing used to hand it back after either, so
  // the map stayed on the old view while the car drove off the screen. Now a
  // preview ends with the request (see [endPreview]) and a drag is undone by
  // the auto-recenter timer, as in Google Maps' navigation.

  /// How long after the driver's last touch the camera returns to the car.
  static const Duration _autoRecenterAfter = Duration(seconds: 8);
  Timer? _autoRecenterTimer;
  bool _previewFree = false;
  Timer? _previewTimer;
  bool _multiTouch = false;

  void _scheduleAutoRecenter([Duration after = _autoRecenterAfter]) {
    _autoRecenterTimer?.cancel();
    _autoRecenterTimer = Timer(after, () {
      if (_cameraMode == CarCameraMode.free && !_multiTouch && !_previewFree) {
        onRecenterPressed();
      }
    });
  }

  /// The driver touched the map (down, move or up): a free camera that they
  /// are still working on is not handed back until they stop for a while.
  void userTouchedMap() {
    if (_cameraMode == CarCameraMode.free && !_previewFree) {
      _scheduleAutoRecenter();
    }
  }

  /// Two or more fingers are on the map (pinch zoom, rotate, tilt). That is
  /// the driver adjusting the view, NOT leaving the car: follow stays on, the
  /// per-tick camera just stops fighting the gesture until the fingers lift.
  void beginMultiTouch() {
    _multiTouch = true;
    _autoRecenterTimer?.cancel();
  }

  void endMultiTouch() {
    if (!_multiTouch) return;
    _multiTouch = false;
    // Let the gesture's own animation settle, then keep the zoom it reached
    // (only when the camera is following; a free map keeps whatever it has).
    holdCamera(const Duration(milliseconds: 700));
    if (_cameraMode != CarCameraMode.free) _adoptZoomAfterHold = true;
    // beginMultiTouch cancels the free-map timer while the gesture is active.
    // Restart it on lift so a pinch/rotate cannot leave the moving car offscreen.
    userTouchedMap();
  }

  /// Off-ride: a request's route preview is showing, so the map is freed to
  /// show it. It's given back by [endPreview] — or after a while anyway, so a
  /// missed hand-back can't leave the map frozen.
  void _enterPreviewFree() {
    _previewFree = true;
    _setCameraMode(CarCameraMode.free);
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(seconds: 15), endPreview);
  }

  /// The request preview is over (declined, expired, cancelled, taken by
  /// another driver): follow the car again.
  void endPreview() {
    _previewTimer?.cancel();
    if (!_previewFree) return;
    _previewFree = false;
    if (_carTrackingActive || _cameraMode != CarCameraMode.free) return;
    _setCameraMode(CarCameraMode.follow);
    _engageCamera();
  }

  void _setCameraMode(CarCameraMode mode) {
    if (mode == _cameraMode) return;
    _cameraMode = mode;
    if (mode != CarCameraMode.free) {
      _overview = false;
      _autoRecenterTimer?.cancel();
      _previewFree = false;
      _previewTimer?.cancel();
    }
    // The camera has to swing into the new mode before per-tick moves resume.
    _navCamEngaged = false;
    notifyListeners(); // the recenter button's icon shows the mode
  }

  void setCarTrackingActive(bool active) {
    // A new ride starts on the route overview, and — as Google Maps' Start
    // does — the tilted driving view swings in once the car moves, whatever
    // the map was doing before. (Start Ride keeps tracking active, so the
    // camera stays in whichever view the driver used on the way to the
    // pickup.)
    if (active && !_carTrackingActive) {
      _carTrackingActive = true;
      _placeNavDriving = false; // a ride ends place navigation
      _navZoomCalc.reset(speedMps: 0);
      _setCameraMode(CarCameraMode.followHeading);
      _navCamEngaged = false;
      return;
    }
    _carTrackingActive = active;
  }

  void setMapSheetExtent(double extent) {
    final next = extent.clamp(0.0, 1.0).toDouble();
    if ((_mapSheetExtent - next).abs() < 0.001) return;
    _mapSheetExtent = next;
    notifyListeners();
  }

  /// True once [initializeMapCache] has run, whether or not it got a fix —
  /// so a map mounting with GPS off doesn't ask for permission every time.
  bool get initializeAttempted => _initializeAttempted;
  bool _initializeAttempted = false;

  Future<void> initializeMapCache() async {
    _initializeAttempted = true;
    try {
      await _loadCarIcon();
      await loadMapStyle();
      bool serviceEnabled;
      LocationPermission permission;

      // Test if location services are enabled.
      serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        // Use fallback if disabled
        _setFallbackLocation();
        return;
      }

      permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          _setFallbackLocation();
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        _setFallbackLocation();
        return;
      }

      // When we reach here, permissions are granted and we can
      // continue accessing the position of the device.
      Position position = await Geolocator.getCurrentPosition();
      _cachedLocation = LatLng(position.latitude, position.longitude);
      _isLocationInitialized = true;
      _updateCurrentMarker();
    } catch (e) {
      debugLog('❌ Error initializing map cache: $e');
      _setFallbackLocation();
    }
  }

  Future<void> loadMapStyle() async {
    try {
      // The map widgets read [isNightMap] on the notify below and switch
      // the light preset.
      final isDark = _isDarkTheme;
      // The car badge has a dark-theme version: swap it in with the map style.
      // The new badge is loaded BEFORE the old one is dropped: clearing it
      // first lets the marker update fall back to a default pin for a few
      // frames during a day/night switch.
      if (_topCar != null && _topCarIsDark != isDark) {
        final next = await _loadBadge(isDark);
        // Skip if the theme changed again while loading; that change swaps it.
        if (next != null && _isDarkTheme == isDark) {
          _topCar = next;
          _topCarIsDark = isDark;
          final pos = _carPos;
          if (pos != null) _setCarMarker(pos, _carHeading);
        }
      }
      notifyListeners();
    } catch (e) {
      debugLog('❌ Error loading map style: $e');
    }
  }

  /// Where the map camera opens before (or without) a real GPS fix:
  /// downtown Vancouver, a Riden market. Camera only — it is never written
  /// into [cachedLocation].
  static const LatLng cameraFallback = LatLng(49.2827, -123.1207);

  /// No fix (GPS off, permission denied, or the first fix failed). Nothing is
  /// invented: [cachedLocation] stays null and [isLocationInitialized] false
  /// until a real fix arrives, so SOS, the duty clock/heartbeat and routing
  /// never send a made-up position. Maps open on [cameraFallback] instead.
  void _setFallbackLocation() {
    notifyListeners();
  }

  /// Whether the app is in its dark theme (the map defaults to dark until the
  /// ThemeController exists).
  bool get _isDarkTheme {
    try {
      if (Get.isRegistered<ThemeController>()) {
        return Get.find<ThemeController>().isDark;
      }
    } catch (_) {}
    return true;
  }

  MapIcon? _carIcon;

  // The driver's own position is the Riden navigation badge
  // (assets/images/driver_nav_icon.png): a round badge whose arrow points the
  // way the car is heading. It is drawn facing the screen, so the circle
  // stays round even in the tilted driving view, and rotated by the car's
  // heading RELATIVE to the map's real bearing.
  //
  // Sizes are on-screen logical pixels, fixed regardless of zoom.
  static const double _carTopSize = 60; // the badge's diameter

  double _mapZoom = 15;

  CameraPosition? _lastCamera;

  /// The map's bearing and tilt, rounded to half a degree, for the compass
  /// button. It changes only when those do — not on every pan or zoom frame,
  /// which the per-tick follow camera produces continuously.
  final ValueNotifier<({double bearing, double tilt})> cameraView =
      ValueNotifier((bearing: 0, tilt: 0));

  /// Every camera frame, from RidenMap.onCameraMove. Keeps the map's real
  /// zoom (the follow camera keeps the driver's zoom) and the compass
  /// button's bearing/tilt. The badge's arrow needs nothing here: it is a
  /// map-aligned symbol, so the map itself turns it as the bearing changes.
  void onCameraMoved(CameraPosition position) {
    _mapZoom = position.zoom;
    _lastCamera = position;
    cameraView.value = (
      bearing: (position.bearing * 2).round() / 2,
      tilt: (position.tilt * 2).round() / 2,
    );
  }

  // Glides the car marker exactly along the drawn route between GPS pings.
  final RouteFollower _carFollower = RouteFollower();

  // ── Map options during a ride ──────────────────────────────────────────

  bool _overview = false;

  /// The whole remaining route is on screen (the driver asked for it).
  bool get isRouteOverview => _overview;

  /// Route overview: frames the car and everything still ahead — the road to
  /// the pickup or drop-off and any stops — then, like Google Maps, returns to
  /// the driving view by itself after a while (or on the next tap).
  Future<void> toggleRouteOverview() async {
    if (_overview) {
      await onRecenterPressed();
      return;
    }
    final c = _mapController;
    final car = _carPos ?? _cachedLocation;
    final ahead = remainingCarRoutePoints();
    if (c == null || car == null || ahead == null || ahead.length < 2) return;
    var minLat = car.latitude, maxLat = car.latitude;
    var minLng = car.longitude, maxLng = car.longitude;
    for (final p in ahead) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude);
      maxLng = math.max(maxLng, p.longitude);
    }
    _previewFree = false;
    _setCameraMode(CarCameraMode.free);
    _overview = true;
    notifyListeners();
    _scheduleAutoRecenter(const Duration(seconds: 20));
    // Frame it ourselves: Google's fit-bounds call is ignored while the map is
    // tilted (the driving view), so work out the centre and zoom for a flat,
    // north-up view, leaving room for the turn banner above and the ride
    // sheet below.
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final w = view.physicalSize.width / view.devicePixelRatio;
    final h = view.physicalSize.height / view.devicePixelRatio;
    const topInset = 150.0; // status bar + turn banner
    final bottomInset = (_mapSheetExtent * h).clamp(0.0, h * 0.5) + 30;
    final fit = overviewCamera(
      minLat: minLat,
      maxLat: maxLat,
      minLng: minLng,
      maxLng: maxLng,
      widthPx: w,
      heightPx: h,
      topInset: topInset,
      bottomInset: bottomInset,
    );
    try {
      await c.animateCamera(CameraUpdate.newCameraPosition(fit));
    } catch (e) {
      debugPrint('⚠️ [MapCache] route overview skipped: $e');
    }
  }

  /// A flat, north-up camera that shows the box with [topInset] px free at the
  /// top and [bottomInset] px at the bottom of a [widthPx] x [heightPx] screen.
  @visibleForTesting
  static CameraPosition overviewCamera({
    required double minLat,
    required double maxLat,
    required double minLng,
    required double maxLng,
    required double widthPx,
    required double heightPx,
    double topInset = 0,
    double bottomInset = 0,
    double sidePad = 44,
  }) {
    double mercY(double lat) {
      final r = lat * math.pi / 180;
      return math.log(math.tan(math.pi / 4 + r / 2));
    }

    final visW = math.max(80.0, widthPx - 2 * sidePad);
    final visH = math.max(80.0, heightPx - topInset - bottomInset);
    // Degenerate boxes (a point) still get a sensible street-level zoom.
    final lngDelta = math.max(maxLng - minLng, 1e-5);
    final latFrac = math.max(
      (mercY(maxLat) - mercY(minLat)) / (2 * math.pi),
      1e-8,
    );
    final lngZoom = math.log(visW * 360 / (256 * lngDelta)) / math.ln2;
    final latZoom = math.log(visH / 256 / latFrac) / math.ln2;
    final zoom = math.min(math.min(lngZoom, latZoom), 19.0).clamp(3.0, 19.0);
    final centerLat = (minLat + maxLat) / 2;
    final centerLng = (minLng + maxLng) / 2;
    // The visible band's centre is below the screen centre by this many px, so
    // the camera must look that far north of the route's centre.
    final dPx = (topInset + visH / 2) - heightPx / 2;
    final degPerPx =
        360 / (256 * math.pow(2, zoom)) * math.cos(centerLat * math.pi / 180);
    return CameraPosition(
      target: LatLng(centerLat + dPx * degPerPx, centerLng),
      zoom: zoom,
    );
  }

  /// Zoom buttons (a pinch is hard to do while driving). In the driving view
  /// the step is added to the driver's own zoom, which then stays until they
  /// recenter; on a free map it is a plain zoom.
  void zoomBy(double delta) {
    final c = _mapController;
    if (c == null) return;
    if (_carTrackingActive &&
        _cameraMode != CarCameraMode.free &&
        _navCamEngaged) {
      _navZoomCalc.userOffset = (_navZoomCalc.userOffset + delta)
          .clamp(-5.0, 3.0)
          .toDouble();
      return;
    }
    holdCamera(const Duration(milliseconds: 500));
    try {
      unawaited(c.animateCamera(CameraUpdate.zoomBy(delta)));
    } catch (_) {}
  }

  /// Metres along the drawn route the car has gone, and the route's length —
  /// for turn-by-turn guidance.
  double get carRouteProgress =>
      _carFollower.hasRoute ? _carFollower.progress : 0;
  double get carRouteLength => _carFollower.length;

  /// Feed the car-follower the current route polyline (driver→pickup or
  /// pickup→destination). Call whenever the tracking route is (re)drawn.
  void setRouteForCar(List<LatLng> points) {
    final liveCar = _carPos;
    final live = _exactGlide && _carTicker != null && liveCar != null;
    final liveSpeed = _lineSpeed;
    _carFollower.setRoute(points);
    _onRoute = false;
    _merge = null;
    if (live) {
      // A live car keeps going (a reroute must not freeze it until the next
      // fix): free-smoothed from where it is drawn; the next fix puts it on
      // the new line.
      _live.place(
        liveCar,
        _nowSecs,
        heading: _carHeading,
        speedMps: liveSpeed,
      );
      _carFollower.progress = _carFollower.hasRoute
          ? _carFollower.snap(liveCar)
          : 0;
      _carTargetD = _carFollower.progress;
      _carTargetPos = null;
      _segStart = null;
      _carSpeed = 0;
      return;
    }
    // A new route invalidates every in-flight animation value: the old target
    // distance, the eased position, and the cached sprite frame all refer to
    // the previous polyline. Stop, re-anchor to where the car actually is, and
    // let the next GPS fix set a fresh target — otherwise the car eases away
    // from a phantom start point, which is what made accepting a request look
    // like a jump followed by a drag.
    stopCarAnimation();
    _carFollower.progress = 0;
    final here = _cachedLocation;
    if (here != null && _carFollower.hasRoute) {
      _carFollower.progress = _carFollower.snap(here);
    }
    _carTargetD = _carFollower.progress;
    _carTargetPos = null;
    _segStart = null;
    _carSpeed = 0;
  }

  /// The route's remaining vertices ahead of the car's current animated
  /// position — the same [_carFollower] the marker itself glides along, so
  /// this always matches what's on screen. Null when there's no route to
  /// trim. Used to redraw the polyline as only the stretch still ahead,
  /// without re-fetching or altering the underlying OSRM route.
  List<LatLng>? remainingCarRoutePoints() {
    if (!_carFollower.hasRoute) return null;
    return _carFollower.remainingFrom(_carFollower.progress);
  }

  /// Perpendicular distance (metres) from [pos] to the nearest point on the
  /// currently drawn car route — null when there's no route to measure
  /// against. TrackingService polls this on each GPS fix to detect when the
  /// driver has deviated from the route; it never affects the car marker.
  double? distanceOffRoute(LatLng pos) {
    if (!_carFollower.hasRoute) return null;
    return _carFollower.distanceToRoute(pos);
  }

  /// Places/updates the driver's blue location marker at [pos].
  /// Moves the car marker ONLY — the camera is deliberately left alone.
  ///
  /// This used to re-point the camera on every tick (~30/sec) with
  /// bearing: heading and a 65-degree tilt, i.e. a chase cam. At that rate any
  /// small heading wobble rotates the entire map, so the world lurched even
  /// when the car itself was moving perfectly. The passenger app keeps a
  /// north-up map and simply slides the car along the route, which is what
  /// reads as smooth; the route is already framed once by fitBounds() when it
  /// is drawn.
  ///
  /// [smoothCamera] is retained for callers that genuinely want a one-off
  /// camera move; the per-tick path passes false and no longer touches it.
  void _placeCar(LatLng pos, double heading, {bool smoothCamera = true}) {
    _cachedLocation = pos;
    _isLocationInitialized = true;
    _setCarMarker(pos, heading);
    notifyListeners();
    // No camera work here. Per-tick camera moves are what made the map lurch;
    // the marker moving against a stable map is the whole point.
    if (smoothCamera && _mapController != null) {
      _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: pos, zoom: _navZoom),
        ),
      );
    }
  }

  /// The navigation badge, arrow turned to [heading] on screen.
  void _setCarMarker(LatLng pos, double heading) {
    _carPos = pos;
    _cachedMarkers.removeWhere((m) => m.markerId.value == 'driver_car');
    _cachedMarkers.add(
      Marker(
        markerId: const MarkerId('driver_car'),
        position: pos,
        icon: _topCar ?? _carIcon ?? MapIcon.defaultMarker,
        anchor: const Offset(0.5, 0.5),
        // Not flat: the badge faces the screen (round even in the tilted
        // driving view), but its rotation is a compass heading that turns
        // with the map — on screen that is heading minus the map's real
        // bearing, so it points up in the heading-up view.
        rotation: heading,
        rotateWithMap: true,
        flat: false,
        zIndexInt: 10,
      ),
    );
    // The badge carries its own ring; the old blue halo under the car would
    // only peek out around it.
    _cachedCircles.removeWhere((c) => c.circleId.value == 'driver_halo');
  }

  /// The car is driven by ONE continuous ticker; a GPS fix only moves the
  /// TARGET, it never starts an animation of its own.
  ///
  /// The previous design ran a fixed ~2s glide per fix. Fixes arrive roughly
  /// every 0.6s (distanceFilter is 5m), so each glide was superseded about a
  /// third of the way through and the car's speed reset at every restart —
  /// which is what read as stuttering. Easing a single marker toward a moving
  /// target decouples animation smoothness from fix cadence entirely.
  Timer? _carTicker;
  bool _carTickBusy = false;
  double _carTargetD = 0; // target distance along the route, metres
  LatLng? _carTargetPos; // straight-line target used before a route exists
  double _carTargetHeading = 0;
  double _lastHeading = 0;
  int _exactLocationGeneration = 0;

  // Where the car is DRAWN. Kept apart from _cachedLocation, which
  // updateLocation() sets to the raw fix — easing from that would make the
  // off-ride glide start at its own destination and jump.
  LatLng? _carPos;

  // Off-ride glide: straight line from where the car was drawn to the latest
  // fix, paced over the interval between fixes so it arrives about when the
  // next one does (same idea as _carSpeed along a route).
  LatLng? _lineFrom;
  DateTime? _lineStart;
  double _lineSecs = 1.0;
  double _lineSpeed = 0; // m/s of the current off-ride glide

  /// The heading the car is DRAWN at. Eased toward the travel direction each
  /// tick, so the car swings through a bend the way Google Maps' puck does
  /// instead of snapping by the full angle at every polyline vertex or GPS
  /// course jump.
  double _carHeading = 0;

  /// Share of the remaining turn applied per 50 ms tick (a 90° corner
  /// settles in roughly half a second), capped so a U-turn or bad course
  /// reading still rotates visibly instead of flipping in one frame.
  static const double _carTurnEase = 0.3;
  static const double _carMaxTurnPerTick = 12.0; // degrees; 240°/s

  /// Signed shortest-arc difference [to] − [from], in −180..180, so 359 → 1
  /// turns 2° rather than 358°.
  static double _angleDiff(double from, double to) =>
      ((to - from + 540) % 360) - 180;

  /// Heading the car is currently drawn at, so a remounted map view can keep
  /// it instead of resetting the car to face north.
  double get carHeading => _carHeading;

  double _turnCarToward(double target) {
    final maxTurn = _carMaxTurnPerTick * _tickScale;
    final step = (_angleDiff(_carHeading, target) * _perTick(_carTurnEase))
        .clamp(-maxTurn, maxTurn);
    _carHeading = (_carHeading + step + 360) % 360;
    return _carHeading;
  }

  /// About 60 fps: the car and the follow camera are placed together on
  /// every tick, with no camera animation in between (see [_moveCamera]).
  ///
  /// At 20 fps each tick was a 50 ms `easeTo`, and Mapbox eases those out
  /// (fast, then slowing to a stop): the map's speed pulsed 20 times a
  /// second, which read as a shake while driving. Marker pushes can't pile
  /// up at this rate: the map view coalesces them (one in flight at a time).
  static const Duration _carTick = Duration(milliseconds: 16);

  /// The eases below were tuned per 50 ms tick; [_perTick] keeps their feel
  /// whatever the tick rate (and when a tick runs late).
  static const double _easeTickSecs = 0.05;
  DateTime? _lastTickAt;
  double _tickScale = 1;

  /// [share] of a gap closed per 50 ms, as the share for this tick.
  double _perTick(double share) =>
      1 - math.pow(1 - share, _tickScale).toDouble();

  /// [share] of a gap closed per 50 ms, as the share for one tick of
  /// [tickSecs] (ticks over 100 ms count as 100 ms).
  @visibleForTesting
  static double easeShareFor(double share, double tickSecs) =>
      1 -
      math.pow(1 - share, tickSecs.clamp(0.0, 0.1) / _easeTickSecs).toDouble();

  /// Measures this tick's length, for [_perTick].
  void _beginTick() {
    final now = DateTime.now();
    final last = _lastTickAt;
    _lastTickAt = now;
    final secs = last == null
        ? _carTick.inMicroseconds / 1e6
        : now.difference(last).inMicroseconds / 1e6;
    _tickScale = secs.clamp(0.0, 0.1) / _easeTickSecs;
  }

  /// Along a route the car moves at a CONSTANT speed instead of easing.
  /// Exponential easing covers most of the gap immediately and then crawls, so
  /// with fixes arriving in steps the car sprints and waits — the opposite of
  /// smooth. Speed is recomputed only when a new target arrives: cover the gap
  /// over roughly the interval until the next one, so motion is continuous and
  /// paced to the data rate rather than to the frame rate.
  ///
  /// Position is interpolated on the wall clock from where the car was DRAWN
  /// when the fix arrived ([_segFromD] at [_segStart]). The previous version
  /// coasted at this speed AND closed 6% of the gap per tick on top, counting
  /// the gap twice: the car reached each fix in about half the interval,
  /// overshot on the leftover speed and was pulled back — a surge and sag on
  /// every fix, which the chase cam turned into a lurching map.
  double _carSpeed = 0; // metres per second along the route
  DateTime? _lastTargetAt;
  double _segFromD = 0;
  DateTime? _segStart;
  double _segSecs = 1.0;

  /// If the next fix is late, keep rolling at the same speed for this share
  /// of an interval (dead reckoning, as Google Maps does), then stop — so a
  /// stop at a light or lost GPS doesn't send the car on down the road.
  static const double _carCoastShare = 0.3;

  /// Sane bounds for the measured fix interval; a first fix or a stalled GPS
  /// shouldn't produce an absurd speed.
  static const double _minInterval = 0.3;
  static const double _maxInterval = 6.0;

  /// ~144 km/h. Anything faster is bad data, not a car.
  static const double _carMaxSpeed = 40.0;

  // ── Heading-up (navigation) camera ──────────────────────────────────────
  //
  // The map turns so the direction of travel points UP the screen. The earlier
  // attempt did this from _placeCar on every tick (~30/sec) using the raw
  // heading, and that is why the map lurched: GPS heading is noisy, so the
  // world twitched several degrees back and forth many times a second.
  //
  // Two things make it smooth: the bearing is low-pass filtered, and the camera
  // is only re-pointed a few times a second rather than every frame. The CAR
  // still updates at 20fps — only the camera is slowed.
  double _camBearing = 0;
  double _camZoom = _navZoomSlow;

  /// Whether the camera is in the driving view yet. A leg starts on the
  /// fitBounds overview; the first moving tick swings into the chase view
  /// over 600 ms (like Google Maps' Start) instead of cutting there inside a
  /// single 50 ms tick, and per-tick moves wait for that swing to finish.
  bool _navCamEngaged = false;
  DateTime? _navCamHoldUntil;

  /// Share of the bearing difference applied per 50 ms tick. At 20 ticks/s
  /// this settles a 90° turn in about a second — the same lazy, damped swing
  /// Google Maps has — while still absorbing GPS heading noise.
  static const double _camBearingEase = 0.12;

  /// Zoom eases toward a speed-dependent target: close in when crawling,
  /// pulled back on faster roads so more of what is coming stays visible.
  static const double _camZoomEase = 0.05;

  /// Pitch eases toward the speed's pitch ([NavCameraMotion.pitchForSpeed])
  /// more slowly still: the horizon leans out as the car gets going rather
  /// than bobbing with every change of speed.
  static const double _camTiltEase = 0.04;
  double _camTilt = NavCameraMotion.slowPitch;

  double get _targetTilt =>
      NavCameraMotion.pitchForSpeed(_navZoomCalc.smoothedSpeed);

  /// Below this speed heading is meaningless (a stationary phone's reported
  /// heading wanders freely), so the map holds its current rotation.
  static const double _camMinSpeedForTurn = 1.0; // m/s

  /// Past this the fix isn't travel, it's a relocation (GPS jump, new route) —
  /// easing across it would send the car sliding through buildings.
  static const double _carSnapThreshold = 80.0;

  MapIcon? _topCar;
  // Which theme [_topCar] was loaded for.
  bool _topCarIsDark = false;

  /// The navigation badge. Light theme: the cream badge with the orange ring.
  /// Dark theme: the same badge recoloured (dark indigo disc, soft ring) so it
  /// blends into the dark map instead of glowing on it.
  Future<MapIcon?> _loadBadge(bool dark) async {
    try {
      return await MapIcon.asset(
        const ImageConfiguration(),
        dark
            ? 'assets/images/driver_nav_icon_dark.png'
            : 'assets/images/driver_nav_icon.png',
        width: _carTopSize,
        height: _carTopSize,
      );
    } catch (_) {
      return null;
    }
  }

  Future<MapIcon> _carSprite() async {
    if (_topCar != null) return _topCar!;
    final dark = _isDarkTheme;
    final badge = await _loadBadge(dark);
    // Concurrent callers: the first to finish wins (loadMapStyle re-checks the
    // theme and swaps if it differs).
    if (_topCar != null) return _topCar!;
    if (badge != null) {
      _topCar = badge;
      _topCarIsDark = dark;
      return badge;
    }
    _topCar = await _generateCarIcon();
    return _topCar!;
  }

  Future<MapIcon> _generateCarIcon({double size = _carTopSize}) async {
    if (_carIcon != null) return _carIcon!;

    // Use the same top-down car image the passenger app uses so the moving
    // marker looks identical in both apps.
    try {
      _carIcon = await MapIcon.asset(
        const ImageConfiguration(),
        'assets/images/car_marker.png',
        width: _carTopSize,
        height: _carTopSize,
      );
      return _carIcon!;
    } catch (_) {}

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, size, size));
    final double cx = size / 2;
    final double cy = size / 2;
    canvas.drawCircle(
      Offset(cx, cy),
      size * 0.45,
      Paint()
        ..color = const Color(0x334FC3F7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, cy),
        width: size * 0.38,
        height: size * 0.62,
      ),
      Radius.circular(size * 0.12),
    );
    canvas.drawRRect(bodyRect, Paint()..color = const Color(0xFF1A1A2E));
    canvas.drawRRect(
      bodyRect,
      Paint()
        ..color = const Color(0xFF4FC3F7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    final wsRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, cy - size * 0.12),
        width: size * 0.26,
        height: size * 0.13,
      ),
      Radius.circular(size * 0.04),
    );
    canvas.drawRRect(wsRect, Paint()..color = const Color(0x994FC3F7));
    for (final dx in [-size * 0.11, size * 0.11]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(cx + dx, cy - size * 0.27),
            width: size * 0.08,
            height: size * 0.05,
          ),
          Radius.circular(size * 0.02),
        ),
        Paint()..color = const Color(0xFFFFEB3B),
      );
    }
    for (final dx in [-size * 0.11, size * 0.11]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(cx + dx, cy + size * 0.27),
            width: size * 0.08,
            height: size * 0.04,
          ),
          Radius.circular(size * 0.02),
        ),
        Paint()..color = const Color(0xFFEF5350),
      );
    }
    final picture = recorder.endRecording();
    final img = await picture.toImage(size.toInt(), size.toInt());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      return MapIcon.defaultMarkerWithHue(MapIcon.hueAzure);
    }
    _carIcon = MapIcon.bytes(
      byteData.buffer.asUint8List(),
      width: _carTopSize,
      height: _carTopSize,
    );
    return _carIcon!;
  }

  Future<void> _loadCarIcon() async {
    // Warm the badge so the first car tick never waits on an asset load.
    await _carSprite();
  }

  void _updateCurrentMarker({double? heading}) {
    if (_cachedLocation != null) {
      _cachedMarkers.removeWhere((m) => m.markerId.value == 'current_pos');
      notifyListeners();
    }
  }

  /// Places or updates the driver car marker on the map.
  Future<void> setDriverCarMarker(LatLng position, {double heading = 0}) async {
    // Guarantee the badge icon is ready before the marker is (re)placed —
    // without this, a placement that races the asset's async decode falls
    // back to Google's plain default pin (see _setCarMarker), and since the
    // marker is only redrawn on movement/heading change, a stationary
    // driver could be stuck seeing the plain pin instead of the car badge.
    // Cheap after the first call: _carSprite() just returns the cached icon.
    await _carSprite();
    if (_carFollower.hasRoute) {
      // Re-anchor the follower on the placement too. Moving only the marker
      // left progress where it was, so the next tick drew the car back at
      // the old spot — a jump away from the pin after Arrive / Start Ride.
      _carFollower.progress = _carFollower.snap(position);
      _carTargetD = _carFollower.progress;
      _segStart = null;
      _carSpeed = 0;
      heading = _carFollower.headingAt(_carFollower.progress);
    }
    final isNew = !_cachedMarkers.any((m) => m.markerId.value == 'driver_car');
    // A placement, not travel: drop any in-flight glide and turn.
    _carHeading = heading;
    _carTargetHeading = heading;
    _carTargetPos = null;
    _lineFrom = null;
    _setCarMarker(position, heading);
    _lastHeading = heading;
    notifyListeners();
    // (Google's iOS map needed a 1 px camera nudge to draw a freshly added
    // marker; Mapbox draws source updates directly, so a new marker needs
    // nothing.)
    if (!isNew && !_carTrackingActive && _cameraMode != CarCameraMode.free) {
      // A relocation while following off-ride (GPS back after a parkade or
      // tunnel, a jump over 80 m): no glide runs, so swing the camera there.
      _navCamEngaged = false;
      _engageCamera();
    }
  }

  /// Place the driver icon at the real GPS fix without snapping it to the
  /// route or easing it away from the reported coordinates. Route snapping is
  /// useful for route playback, but it makes a live position look inaccurate.
  Future<void> setDriverCarMarkerAtExactLocation(
    LatLng position, {
    double heading = 0,
  }) async {
    final generation = ++_exactLocationGeneration;
    stopCarAnimation();
    // A placement: the next live fix carries on from here.
    _exactGlide = false;
    _carPos = position;
    _cachedLocation = position;
    _isLocationInitialized = true;
    _carHeading = heading;
    _carTargetHeading = heading;
    _carTargetPos = null;
    _lineFrom = null;
    _lineStart = null;
    _segStart = null;
    _carSpeed = 0;
    _setCarMarker(position, heading);
    notifyListeners();

    await _carSprite();
    if (generation != _exactLocationGeneration || _carPos != position) return;
    _setCarMarker(position, heading);
    notifyListeners();
  }

  // ── Live GPS glide ──────────────────────────────────────────────────────
  //
  // Live fixes are drawn by [LiveCarSmoother]: a smoothed position and
  // velocity, blended so the car's position and speed stay continuous from
  // one fix to the next, dead-reckoning between them, still while parked.
  // The previous glide started a new straight line at every fix, aimed at the
  // fix pushed up to 40 m ahead along the raw GPS course: on a real phone the
  // car surged once a second, weaved with course noise, drifted while parked
  // and spun to the stopped phone's course (see test/live_car_smoothness_test).

  /// Live fixes are drawn by [_live] (or [_lock] on a route), not by the
  /// route playback.
  bool _exactGlide = false;
  final LiveCarSmoother _live = LiveCarSmoother();

  // On a route the live car is locked to the line ([RouteCarLock]): fixes are
  // projected onto it, so GPS noise across the road never shows. A fix more
  // than [_routeLockMetres] (or twice its accuracy) off the line is the
  // driver leaving the route; after [_offRouteFixesToLeave] of them in a row
  // the car follows the GPS freely ([_live]) until it is back on the line.
  final RouteCarLock _lock = RouteCarLock();
  bool _onRoute = false;
  int _offRouteFixes = 0;
  double _lockDrawnD = 0;
  static const double _routeLockMetres = 30;
  static const int _offRouteFixesToLeave = 2;

  // Joining the line from beside it: the sideways gap (lat, lng) slides to
  // nothing over [_mergeSecs] instead of the car hopping onto the line.
  (double, double)? _merge;
  double _mergeAt = 0;
  static const double _mergeSecs = 0.8;

  static double get _nowSecs =>
      DateTime.now().microsecondsSinceEpoch / Duration.microsecondsPerSecond;

  /// A live GPS fix (raw: no route snapping, which put the car beside or
  /// behind the driver). [heading] is the GPS course and [speedMps] the GPS
  /// speed (either < 0 when unknown); [accuracyM] is the fix's accuracy. A
  /// first fix, or a jump over [_carSnapThreshold] (tunnel, parkade), is
  /// placed.
  Future<void> glideCarToExactLocation(
    LatLng fix, {
    required double heading,
    double speedMps = -1,
    double accuracyM = 10,
  }) async {
    final now = _nowSecs;
    final drawn = _carPos;
    final hasCar = _cachedMarkers.any((m) => m.markerId.value == 'driver_car');
    if (drawn == null || !hasCar) {
      await setDriverCarMarkerAtExactLocation(fix, heading: heading);
      _live.place(fix, now, heading: heading, speedMps: speedMps);
      _exactGlide = true;
      _startCarTicker(); // moving already: carry on until the next fix
      return;
    }
    if (_carFollower.hasRoute) {
      final along = _carFollower.snap(fix, near: _carFollower.progress);
      final onLine = _carFollower.positionAt(along);
      final off = Geolocator.distanceBetween(
        fix.latitude,
        fix.longitude,
        onLine.latitude,
        onLine.longitude,
      );
      final limit = math.max(_routeLockMetres, 2 * accuracyM);
      _offRouteFixes = off <= limit ? 0 : _offRouteFixes + 1;
      if (_offRouteFixes == 0 ||
          (_onRoute && _offRouteFixes < _offRouteFixesToLeave)) {
        _glideOnRoute(drawn, along, now, heading, speedMps, accuracyM);
        return;
      }
    }
    // Off the route (or none): follow the GPS freely, carrying on from where
    // the car is drawn at the speed it is going.
    final carrySpeed = _exactGlide ? _lineSpeed : 0.0;
    if (_onRoute) {
      _onRoute = false;
      _merge = null;
      _live.place(drawn, now, heading: _carHeading, speedMps: carrySpeed);
    } else if (!_exactGlide || !_live.hasFix) {
      // Something else drew the car (a placement, the route glide).
      _live.place(drawn, now, heading: _carHeading);
    } else {
      final at = _live.sample(now).position;
      if (Geolocator.distanceBetween(
            at.latitude,
            at.longitude,
            drawn.latitude,
            drawn.longitude,
          ) >
          3) {
        _live.place(drawn, now, heading: _carHeading, speedMps: carrySpeed);
      }
    }
    final glided = _live.addFix(
      fix,
      now,
      accuracyM: accuracyM,
      speedMps: speedMps,
      course: heading,
    );
    if (!glided) {
      // Relocated: [_live] placed it there; draw it there.
      await setDriverCarMarkerAtExactLocation(fix, heading: heading);
      _exactGlide = true;
      _startCarTicker();
      return;
    }
    _exactGlide = true;
    _carTargetPos = null;
    _lineFrom = null;
    _startCarTicker();
  }

  /// A live fix on the route: smoothed [along] the line by [_lock].
  void _glideOnRoute(
    LatLng drawn,
    double along,
    double now,
    double course,
    double speedMps,
    double accuracyM,
  ) {
    if (!_onRoute || !_exactGlide || !_lock.hasFix) {
      // Joining the line: start from the drawn car's own spot on it, at the
      // speed it is going, and slide the sideways gap away.
      final d0 = _carFollower.snap(drawn, near: _carFollower.progress);
      final p0 = _carFollower.positionAt(d0);
      _merge = (
        drawn.latitude - p0.latitude,
        drawn.longitude - p0.longitude,
      );
      _mergeAt = now;
      _lock.place(d0, now, speedMps: _exactGlide ? _lineSpeed : 0);
      _lockDrawnD = d0;
      _onRoute = true;
    }
    final forward =
        course.isFinite &&
        course >= 0 &&
        speedMps >= LiveCarSmoother.courseMinSpeed &&
        _angleDiff(_carFollower.headingAt(along), course).abs() < 100;
    final glided = _lock.addFix(
      along,
      now,
      accuracyM: accuracyM,
      speedMps: speedMps,
      forward: forward,
    );
    if (!glided) {
      // Relocated along the line (a long gap): drawn there from now on.
      _merge = null;
      _lockDrawnD = along;
    }
    _exactGlide = true;
    _carTargetPos = null;
    _lineFrom = null;
    _startCarTicker();
  }

  void removeDriverCarMarker() {
    _cachedMarkers.removeWhere((m) => m.markerId.value == 'driver_car');
    _cachedCircles.removeWhere((c) => c.circleId.value == 'driver_halo');
    notifyListeners();
  }

  // Navigation camera: heading-up, tilted like Google Maps' driving view
  // (more at speed, see [NavCameraMotion]), car in the lower third with the
  // road ahead filling the screen.
  static const double _navZoomSlow = 18.0; // stopped / city crawl
  static const double _navZoomFast = 16.6; // ~90 km/h and up
  static const double _navZoom = _navZoomSlow;
  // Metres the camera looks ahead of the car at _navZoomSlow and
  // [NavCameraMotion.basePitch]. Scaled by zoom and pitch so the car stays
  // at the same screen height whatever the zoom and pitch.
  static const double _lookAheadMeters = 32.0;

  /// Speed → zoom, with the speed smoothed and the driver's own zoom kept
  /// (see [NavZoom]).
  final NavZoom _navZoomCalc = NavZoom(
    slowZoom: _navZoomSlow,
    fastZoom: _navZoomFast,
  );

  /// The speed the camera zooms by: the glide speed along the route, or — with
  /// no route (it failed to load) — the straight-line glide, so zoom still
  /// follows speed instead of sticking at street level.
  double get _zoomSpeed =>
      _carFollower.hasRoute && !_exactGlide ? _carSpeed.abs() : _lineSpeed;

  /// Back to the plain speed zoom (recenter, a new leg): drops the driver's
  /// own zoom and returns the zoom to start the camera at.
  double _resetNavZoom() {
    _navZoomCalc.reset(speedMps: _zoomSpeed);
    return _navZoomCalc.update(_zoomSpeed);
  }

  double _lookAheadFor(double zoom) =>
      _lookAheadMeters *
      math.pow(2, _navZoomSlow - zoom) *
      NavCameraMotion.lookAheadScale(_camTilt);

  /// A point [meters] ahead of [origin] along [headingDeg], via the standard
  /// flat-earth approximation (accurate enough for these small offsets).
  LatLng _pointAhead(LatLng origin, double headingDeg, double meters) {
    const earthRadius = 6371000.0;
    final rad = headingDeg * (3.141592653589793 / 180.0);
    final dLat =
        (meters * math.cos(rad)) / earthRadius * (180.0 / 3.141592653589793);
    final dLng =
        (meters * math.sin(rad)) /
        (earthRadius * math.cos(origin.latitude * 3.141592653589793 / 180.0)) *
        (180.0 / 3.141592653589793);
    return LatLng(origin.latitude + dLat, origin.longitude + dLng);
  }

  /// Smoothly interpolates the car marker from its current position to [dest]
  /// over ~2 seconds (60fps-stepped) so the movement looks fluid like inDrive,
  /// with the camera framed nav-style: car in the lower third, tilted, facing
  /// the direction of travel.
  /// Records where the car SHOULD be. Movement is handled by [_startCarTicker],
  /// so calling this more often just keeps the target fresher — it never starts
  /// a competing animation.
  Future<void> animateCarTo(LatLng dest, double heading) async {
    final start = _cachedMarkers
        .where((m) => m.markerId.value == 'driver_car')
        .firstOrNull
        ?.position;
    if (start == null) {
      await setDriverCarMarker(dest, heading: heading);
      _carFollower.progress = _carFollower.hasRoute
          ? _carFollower.snap(dest)
          : 0;
      _carTargetD = _carFollower.progress;
      _carTargetHeading = heading;
      return;
    }

    _carTargetHeading = heading;
    _exactGlide = false;

    if (_carFollower.hasRoute) {
      if (_carFollower.progress <= 0) {
        _carFollower.progress = _carFollower.snap(start);
      }
      // Window the snap around where we actually are, so a nearby stretch of
      // the same route can't hijack the target.
      _carTargetD = _carFollower.snap(dest, near: _carFollower.progress);
      _carTargetPos = null;
      // A fix a little BEHIND where the car is drawn (GPS jitter, or the car
      // coasted past a late fix): hold still rather than roll backwards.
      if (_carTargetD < _carFollower.progress &&
          _carFollower.progress - _carTargetD < _carSnapThreshold) {
        _carTargetD = _carFollower.progress;
      }

      // Pace the car to arrive about when the next fix does, so it glides
      // continuously instead of lurching then waiting.
      final now = DateTime.now();
      final double interval = _lastTargetAt == null
          ? 1.0
          : (now.difference(_lastTargetAt!).inMilliseconds / 1000.0).clamp(
              _minInterval,
              _maxInterval,
            );
      _lastTargetAt = now;
      final double gap = _carTargetD - _carFollower.progress;
      _carSpeed = (gap / interval).clamp(-_carMaxSpeed, _carMaxSpeed);
      _segFromD = _carFollower.progress;
      _segStart = now;
      _segSecs = interval;
    } else {
      // No route (online, between rides): glide in a straight line from where
      // the car is drawn, paced like the route case. Placing the marker
      // straight on each fix is what made the idle car hop ~10 m at a time.
      final from = _carPos ?? start;
      final now = DateTime.now();
      _lineSecs = _lastTargetAt == null
          ? 1.0
          : (now.difference(_lastTargetAt!).inMilliseconds / 1000.0).clamp(
              _minInterval,
              _maxInterval,
            );
      _lastTargetAt = now;
      if (Geolocator.distanceBetween(
            from.latitude,
            from.longitude,
            dest.latitude,
            dest.longitude,
          ) >
          _carSnapThreshold) {
        await setDriverCarMarker(dest, heading: heading);
        return;
      }
      _lineSpeed =
          Geolocator.distanceBetween(
            from.latitude,
            from.longitude,
            dest.latitude,
            dest.longitude,
          ) /
          _lineSecs;
      _lineFrom = from;
      _lineStart = now;
      _carTargetPos = dest;
    }

    _startCarTicker();
  }

  void _startCarTicker() {
    if (_carTicker != null) return;
    _carTicker = Timer.periodic(_carTick, (_) async {
      // Timer.periodic doesn't wait for an async callback, so a slow tick would
      // otherwise overlap the next one and two ticks would move the car at once.
      if (_carTickBusy) return;
      _carTickBusy = true;
      try {
        _beginTick();
        await _advanceCar();
      } catch (e) {
        debugLog('🚗 [MapCache] car tick failed: $e');
      } finally {
        _carTickBusy = false;
      }
    });
  }

  /// The car ticker is running: the car is gliding and, while following, the
  /// camera moves with it on every tick.
  @visibleForTesting
  bool get isCarGliding => _carTicker != null;

  void stopCarAnimation() {
    _carTicker?.cancel();
    _carTicker = null;
    _carTickBusy = false;
    _lastTickAt = null;
  }

  Future<void> _advanceCar() async {
    if (_carFollower.hasRoute && !_exactGlide) {
      final gap = _carTargetD - _carFollower.progress;

      // A relocation (GPS jump, new route), not travel — gliding across it
      // would slide the car through buildings.
      if (gap.abs() > _carSnapThreshold) {
        _carFollower.progress = _carTargetD;
        _carSpeed = 0;
        _segStart = null;
        final hdJump = _carFollower.headingAt(_carFollower.progress);
        _carHeading = hdJump;
        _placeCar(
          _carFollower.positionAt(_carFollower.progress),
          hdJump,
          smoothCamera: false,
        );
        return;
      }

      // Steady speed from where the car was drawn when the fix arrived,
      // arriving about when the next fix does; if that fix is late, roll on a
      // little further (dead reckoning) and then stop.
      final segStart = _segStart;
      if (segStart != null) {
        final elapsed =
            DateTime.now().difference(segStart).inMilliseconds / 1000.0;
        final rollFor = _segSecs * (1 + _carCoastShare);
        _carFollower.progress =
            (_segFromD + _carSpeed * math.min(elapsed, rollFor)).clamp(
              0.0,
              _carFollower.length,
            );
        if (elapsed >= rollFor) {
          _segStart = null;
          _carSpeed = 0;
        }
      }

      final d = _carFollower.progress;
      final travel = _carFollower.headingAt(d);
      final pos = _carFollower.positionAt(d);
      _placeCar(pos, _turnCarToward(travel), smoothCamera: false);
      _updateNavCamera(pos, travel);

      // Stopped and done turning: stop ticking until the next fix.
      if (_segStart == null && _angleDiff(_carHeading, travel).abs() < 0.5) {
        stopCarAnimation();
      }
      return;
    }

    if (_exactGlide) {
      _advanceLiveCar();
      return;
    }

    // No route: glide straight toward the last reported position.
    final target = _carTargetPos;
    final from = _lineFrom;
    final started = _lineStart;
    if (target == null || from == null || started == null) {
      stopCarAnimation();
      return;
    }
    final elapsed = DateTime.now().difference(started).inMicroseconds / 1e6;
    final t = (elapsed / _lineSecs).clamp(0.0, 1.0);

    if (t >= 1.0 &&
        _angleDiff(_carHeading, _carTargetHeading).abs() < 0.5 &&
        _cameraSettled) {
      _placeCar(target, _carHeading, smoothCamera: false);
      _syncFollowerTo(target);
      _updateNavCamera(target, _carTargetHeading); // land exactly on the car
      stopCarAnimation();
      return;
    }
    final next = LatLng(
      from.latitude + (target.latitude - from.latitude) * t,
      from.longitude + (target.longitude - from.longitude) * t,
    );
    final hd = _turnCarToward(_carTargetHeading);
    _placeCar(next, hd, smoothCamera: false);
    _syncFollowerTo(next);
    _updateNavCamera(next, _carTargetHeading);
  }

  /// In heading-up follow, keep ticking until the camera has finished
  /// turning too, or it would stop a few degrees short after a turn.
  bool get _cameraSettled =>
      _cameraMode != CarCameraMode.followHeading ||
      _mapController == null ||
      ((_lineSpeed < _camMinSpeedForTurn ||
              _angleDiff(_camBearing, _carTargetHeading).abs() < 0.5) &&
          (!_drivingView || (_camTilt - _targetTilt).abs() < 0.3));

  /// One tick of the live glide: draw the car where [_live] says, facing the
  /// way it is moving, and move the follow camera with it.
  void _advanceLiveCar() {
    if (_onRoute && _carFollower.hasRoute) {
      _advanceCarOnRoute();
      return;
    }
    final now = _nowSecs;
    final s = _live.sample(now);
    final h = s.heading;
    if (h != null) _carTargetHeading = h;
    // Zoom by speed and the camera's turn gate read this.
    _lineSpeed = s.speed;
    final hd = _turnCarToward(_carTargetHeading);
    _placeCar(s.position, hd, smoothCamera: false);
    _syncFollowerTo(s.position);
    _updateNavCamera(s.position, _carTargetHeading);
    if (_live.settledAt(now) &&
        _angleDiff(_carHeading, _carTargetHeading).abs() < 0.5 &&
        _cameraSettled) {
      stopCarAnimation();
    }
  }

  /// The live car on the route line: [_lock]'s distance along it, facing
  /// along the road.
  void _advanceCarOnRoute() {
    final now = _nowSecs;
    final s = _lock.sample(now);
    var d = s.along.clamp(0.0, _carFollower.length).toDouble();
    // GPS noise never walks the car backwards; a real move back (a U-turn
    // is a new route) is further than that.
    if (d < _lockDrawnD && _lockDrawnD - d < _carSnapThreshold) {
      d = _lockDrawnD;
    }
    _lockDrawnD = d;
    var pos = _carFollower.positionAt(d);
    final m = _merge;
    if (m != null) {
      final u = (now - _mergeAt) / _mergeSecs;
      if (u >= 1) {
        _merge = null;
      } else {
        final k = 1 - u * u * (3 - 2 * u);
        pos = LatLng(pos.latitude + m.$1 * k, pos.longitude + m.$2 * k);
      }
    }
    _carTargetHeading = _carFollower.headingAt(d);
    // Zoom by speed and the camera's turn gate read this.
    _lineSpeed = s.speed;
    _carFollower.progress = d;
    _carTargetD = d;
    final hd = _turnCarToward(_carTargetHeading);
    _placeCar(pos, hd, smoothCamera: false);
    _updateNavCamera(pos, _carTargetHeading);
    if (_lock.settledAt(now) &&
        _merge == null &&
        _angleDiff(_carHeading, _carTargetHeading).abs() < 0.5 &&
        _cameraSettled) {
      stopCarAnimation();
    }
  }

  /// Raw-fix gliding ([glideCarToExactLocation]) draws the car at the GPS
  /// position, off the route follower. The trimmed route line, the turn
  /// banner/voice and the multi-stop ETA all read [_carFollower.progress],
  /// so keep it following the drawn car: a windowed snap around where it
  /// was, never stepping back on GPS jitter (a real relocation, more than
  /// [_carSnapThreshold] behind, is taken as is).
  void _syncFollowerTo(LatLng pos) {
    if (!_carFollower.hasRoute) return;
    final d = _carFollower.snap(pos, near: _carFollower.progress);
    final back = _carFollower.progress - d;
    if (back <= 0 || back > _carSnapThreshold) _carFollower.progress = d;
    _carTargetD = _carFollower.progress;
  }

  /// Follow camera, called on every 50 ms car tick while following.
  ///
  /// Each call is a short linear camera animation exactly one tick long, so
  /// successive calls chain into one continuous glide that tracks the (already
  /// smoothed) car — the map moves WITH the car instead of catching up to it
  /// in 4 Hz hops. Bearing and zoom are low-pass filtered here so the world
  /// turns lazily on bends and never twitches on GPS heading noise.
  ///
  /// During a ride: the tilted driving view (heading-up, car in the lower
  /// third, zoom by speed) or the flat north-up navigation view. Off-ride:
  /// flat, car centred at the driver's own zoom, north-up or heading-up.
  void _updateNavCamera(LatLng pos, double heading) {
    final c = _mapController;
    if (c == null || _cameraMode == CarCameraMode.free) return;
    _lastHeading = heading;
    // Fingers on the map (a pinch): leave the camera to the gesture.
    if (_multiTouch) return;
    // Only react to real movement — a stationary phone's GPS drifts, which
    // would spin a heading-up map on a parked car. On a route that's the
    // glide speed along it; otherwise the speed of the straight-line glide
    // (drift produces short, slow glides in random directions).
    final moving =
        (_carFollower.hasRoute && !_exactGlide
            ? _carSpeed.abs()
            : _lineSpeed) >=
        _camMinSpeedForTurn;
    if (!_navCamEngaged) {
      // A ride keeps its route overview until the car actually drives off;
      // the first GPS fix after Accept (often from a parked car) used to
      // swap it for the driving view at once. Recenter still engages at once.
      if (!_carTrackingActive || moving) _engageCamera();
      return;
    }
    final hold = _navCamHoldUntil;
    if (hold != null && DateTime.now().isBefore(hold)) return;
    if (_adoptZoomAfterHold) {
      // A double-tap / pinch zoom during a ride: keep the driver's zoom — it
      // stays as an offset on the speed zoom until they recenter, instead of
      // being pulled back to the speed zoom within a second.
      _adoptZoomAfterHold = false;
      _navZoomCalc.adoptUserZoom(_mapZoom);
      _camZoom = _mapZoom;
    }

    final headingUp = _cameraMode == CarCameraMode.followHeading;
    if (!headingUp) {
      _camBearing = 0;
    } else if (moving) {
      // Eased the shorter way round, never faster than a steady swing.
      _camBearing = NavCameraMotion.turnToward(
        _camBearing,
        heading,
        _perTick(_camBearingEase),
        _tickScale * _easeTickSecs,
      );
    }

    final CameraPosition next;
    if (_drivingView) {
      _camZoom +=
          (_navZoomCalc.update(_zoomSpeed) - _camZoom) * _perTick(_camZoomEase);
      _camTilt += (_targetTilt - _camTilt) * _perTick(_camTiltEase);
      next = headingUp
          ? CameraPosition(
              // Car sits in the lower third with the road ahead visible.
              target: _pointAhead(pos, _camBearing, _lookAheadFor(_camZoom)),
              zoom: _camZoom,
              tilt: _camTilt,
              bearing: _camBearing,
            )
          : CameraPosition(target: pos, zoom: _camZoom, bearing: 0);
    } else {
      next = CameraPosition(target: pos, zoom: _mapZoom, bearing: _camBearing);
    }
    _moveCamera(c, next, null);
  }

  /// One camera move that can't break the 20 fps car tick: a map that has
  /// been disposed makes animateCamera fail, so drop that controller instead
  /// of failing on every tick after it.
  void _moveCamera(RidenMapController c, CameraPosition p, Duration? d) {
    void drop(Object e) {
      // Only a map that is really gone is dropped. One transient platform
      // error (around a resume, say) used to null the controller for good, and
      // the camera stayed dead while the marker kept moving.
      final msg = e.toString().toLowerCase();
      final gone =
          msg.contains('disposed') ||
          msg.contains('no longer') ||
          msg.contains('not attached') ||
          msg.contains('bad state');
      if (gone && identical(_mapController, c)) _mapController = null;
    }

    try {
      final update = CameraUpdate.newCameraPosition(p);
      // No duration: placed at once, in step with the car (see [_carTick]).
      unawaited(
        (d == null
                ? c.moveCamera(update)
                : c.animateCamera(update, duration: d))
            .catchError(drop),
      );
    } catch (e) {
      drop(e);
    }
  }

  static const Duration _camSwing = Duration(milliseconds: 600);

  /// Swing the camera into the current follow mode in one 600 ms move (like
  /// Google Maps' Start / Re-center), then let the per-tick camera take over.
  Future<void> _engageCamera() async {
    final c = _mapController;
    final pos = _carPos ?? _cachedLocation;
    if (c == null || pos == null || _cameraMode == CarCameraMode.free) return;
    if (_drivingView && _cameraMode == CarCameraMode.followHeading) {
      await resumeNavigationCamera();
      return;
    }
    _navCamEngaged = true;
    _navCamHoldUntil = DateTime.now().add(_camSwing);
    // The drawn car heading stays current while the map is panned away.
    _camBearing = _cameraMode == CarCameraMode.followHeading ? _carHeading : 0;
    final double zoom;
    if (_drivingView) {
      zoom = _camZoom = _resetNavZoom();
    } else {
      // Keep the driver's zoom, as Google Maps does — unless they're zoomed
      // right out, where "on me" means street level.
      zoom = _mapZoom < 15 ? 17.0 : _mapZoom;
    }
    try {
      await c.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: pos, zoom: zoom, bearing: _camBearing),
        ),
        duration: _camSwing,
      );
    } catch (e) {
      debugLog('⚠️ [MapCache] camera swing skipped: $e');
    }
  }

  /// Snap the chase camera onto the car right now (recenter, ride start):
  /// bearing set straight to the current heading so the map swings once into
  /// heading-up rather than easing there over a second.
  Future<void> resumeNavigationCamera() async {
    final c = _mapController;
    final pos = _carPos ?? _cachedLocation;
    if (c == null || pos == null) return;
    _setCameraMode(CarCameraMode.followHeading);
    // The drawn car heading is kept current even while the driver has the
    // map panned away; _lastHeading only advances while following, so after
    // a turn made off-follow it pointed the map the old way.
    _camBearing = _drivingView ? _carHeading : _lastHeading;
    _camZoom = _resetNavZoom();
    _camTilt = _targetTilt;
    _navCamEngaged = true;
    _navCamHoldUntil = DateTime.now().add(_camSwing);
    _moveCamera(
      c,
      CameraPosition(
        target: _pointAhead(pos, _camBearing, _lookAheadFor(_camZoom)),
        zoom: _camZoom,
        tilt: _camTilt,
        bearing: _camBearing,
      ),
      _camSwing,
    );
  }

  /// The recenter button, cycling like Google Maps' my-location button:
  /// free → follow the car → heading-up → north-up → heading-up … During a
  /// ride the first tap goes straight to the driving view, and the toggle is
  /// driving view ↔ flat north-up navigation (Google's compass toggle).
  Future<void> onRecenterPressed() async {
    if (_cameraMode != CarCameraMode.free && !_navCamEngaged) {
      // Following in name but not yet on the car (the ride-start overview,
      // before the car moves): a tap means "take me there", not "switch".
      await _engageCamera();
      return;
    }
    switch (_cameraMode) {
      case CarCameraMode.free:
        _setCameraMode(
          _drivingView ? CarCameraMode.followHeading : CarCameraMode.follow,
        );
      case CarCameraMode.follow:
        _setCameraMode(CarCameraMode.followHeading);
      case CarCameraMode.followHeading:
        _setCameraMode(CarCameraMode.follow);
    }
    if (_mapController == null || (_carPos ?? _cachedLocation) == null) {
      await initializeMapCache();
    }
    await _engageCamera();
  }

  /// The compass button: back to north-up. While following heading-up that
  /// means north-up following; otherwise the map just turns back to north
  /// (and flattens) where it is, like tapping Google Maps' compass.
  Future<void> resetNorth() async {
    if (_cameraMode == CarCameraMode.followHeading) {
      _setCameraMode(CarCameraMode.follow);
      await _engageCamera();
      return;
    }
    final c = _mapController;
    final cam = _lastCamera;
    if (c == null || cam == null) return;
    _navCamHoldUntil = DateTime.now().add(_camSwing);
    _moveCamera(
      c,
      CameraPosition(target: cam.target, zoom: cam.zoom),
      _camSwing,
    );
  }

  Future<void> simulateForwardMovement() async {
    if (_cachedLocation == null || _cachedPolylines.isEmpty) return;
    final polyline = _cachedPolylines.first;
    if (polyline.points.length < 2) return;

    LatLng start = _cachedLocation!;
    LatLng end = polyline.points[1];
    final double heading = Geolocator.bearingBetween(
      start.latitude,
      start.longitude,
      end.latitude,
      end.longitude,
    );
    await animateCarTo(end, heading);
  }

  Future<void> animateMarkerTo(LatLng dest, double heading) async {
    await animateCarTo(dest, heading);
  }

  /// Start following the car (the recenter button's first tap): the driving
  /// view during a ride, north-up following otherwise.
  Future<void> centerOnUser() async {
    if (_cameraMode == CarCameraMode.free) {
      await onRecenterPressed();
    } else {
      await _engageCamera();
    }
  }

  /// Flat, north-up camera on the car. newLatLngZoom keeps the current tilt
  /// and bearing, so after a ride the "north-up" recenter used to leave the
  /// map tilted and rotated from the driving view.
  Future<void> _flatNorthUpOnCar() async {
    final c = _mapController;
    final pos = _carPos ?? _cachedLocation;
    if (c == null || pos == null) return;
    _camBearing = 0;
    try {
      await c.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: pos, zoom: 17.0, tilt: 0, bearing: 0),
        ),
      );
    } catch (e) {
      // The map may already be gone (ride ended while navigating away).
      debugLog('⚠️ [MapCache] flat recenter skipped: $e');
    }
  }

  /// Ride over (completed or cancelled): leave the driving view for the flat
  /// north-up map, following the car, as Google Maps does when navigation
  /// ends. The car stays where it is — it is still the driver's position, and
  /// removing it left the map empty until the driver had moved 10 m.
  Future<void> endNavigation() async {
    stopCarAnimation();
    _setCameraMode(CarCameraMode.follow);
    // The flat move below is this mode's swing-in.
    _navCamEngaged = true;
    _navCamHoldUntil = DateTime.now().add(_camSwing);
    await _flatNorthUpOnCar();
  }

  void updateLocation(LatLng newLocation, {double? heading}) {
    _cachedLocation = newLocation;
    _isLocationInitialized = true;
    _updateCurrentMarker(heading: heading);

    // No camera work here. The follow camera tracks the DRAWN car from the
    // car tick, with or without a ride; panning to each raw fix (this runs on
    // every 2 m of GPS from LocationController) jumped the map ahead of the
    // gliding car, and during a ride yanked the car out of the lower third.
  }

  void updateMarkers(Set<Marker> newMarkers) {
    final preserved = _cachedMarkers
        .where(
          (m) =>
              m.markerId.value == 'current_pos' ||
              m.markerId.value == 'driver_car',
        )
        .toList();

    _cachedMarkers = newMarkers.toSet();
    _cachedMarkers.addAll(preserved);

    notifyListeners();
  }

  void updatePolylines(Set<Polyline> newPolylines) {
    _cachedPolylines = newPolylines;
    notifyListeners();
  }

  /// Red pin at the route's end (pickup while approaching, destination during
  /// the ride). The driver's own position is the native blue my-location dot.
  LatLng? _pendingDestination;
  String? _pendingDestinationTitle;
  String? _pendingDestinationAddress;

  void setDestinationMarker(LatLng point, {String? title, String? address}) {
    _pendingDestination = point;
    _pendingDestinationTitle = title;
    _pendingDestinationAddress = address;
    void put(MapIcon icon) {
      // One flag: the request preview's own ('dropoff') gives way to this one.
      _cachedMarkers.removeWhere(
        (m) =>
            m.markerId.value == 'destination' || m.markerId.value == 'dropoff',
      );
      _cachedMarkers.add(
        Marker(
          markerId: const MarkerId('destination'),
          position: point,
          icon: icon,
          infoWindow: InfoWindow(
            title: _pendingDestinationTitle ?? '',
            snippet: _pendingDestinationAddress ?? '',
          ),
          anchor: MapMarkers.cachedDestination != null
              ? MapMarkers.destinationAnchor
              : const Offset(0.5, 1.0),
        ),
      );
      notifyListeners();
    }

    put(
      MapMarkers.cachedDestination ??
          MapIcon.defaultMarkerWithHue(MapIcon.hueOrange),
    );
    if (MapMarkers.cachedDestination == null) {
      // Not drawn yet: swap the placeholder in once it is, unless the marker
      // was cleared or moved in the meantime.
      MapMarkers.destination().then((icon) {
        if (_pendingDestination == point) put(icon);
      });
    }
  }

  /// Removes the destination marker, if present.
  /// Useful when we only want the pickup marker (non-red) while approaching.
  void clearDestinationMarker() {
    _pendingDestination = null;
    _pendingDestinationTitle = null;
    _pendingDestinationAddress = null;
    // 'dropoff' is the request preview's flag (BookingController).
    _cachedMarkers.removeWhere(
      (m) => m.markerId.value == 'destination' || m.markerId.value == 'dropoff',
    );
    notifyListeners();
  }

  /// The pickup point, shown with the supplied blue pin.
  Future<void> setPickupMarker(
    LatLng point, {
    String? title,
    String? address,
  }) async {
    _pickupPoint = point;
    _pickupTitle = title;
    _pickupAddress = address;
    final icon = await MapMarkers.pickup();
    if (_pickupPoint != point) return; // cleared or moved while drawing
    _cachedMarkers.removeWhere((m) => m.markerId.value == 'pickup');
    _cachedMarkers.add(
      Marker(
        markerId: const MarkerId('pickup'),
        position: point,
        icon: icon,
        infoWindow: InfoWindow(
          title: _pickupTitle ?? '',
          snippet: _pickupAddress ?? '',
        ),
        anchor: MapMarkers.cachedPickup != null
            ? MapMarkers.pickupAnchor
            : const Offset(0.5, 1.0),
        zIndexInt: 3,
      ),
    );
    notifyListeners();
  }

  LatLng? _pickupPoint;
  String? _pickupTitle;
  String? _pickupAddress;

  void clearPickupMarker() {
    _pickupPoint = null;
    _pickupTitle = null;
    _pickupAddress = null;
    _cachedMarkers.removeWhere((m) => m.markerId.value == 'pickup');
    notifyListeners();
  }

  /// Numbered pins for the ride's pending stops, replacing the previous set.
  /// [stops] maps each stop's number (its place in the whole ride, so finished
  /// stops leave gaps rather than renumbering) to its position.
  Future<void> setStopMarkers(Map<int, LatLng> stops) async {
    _stopPoints = Map.of(stops);
    final icons = {for (final n in stops.keys) n: await MapMarkers.stop(n)};
    if (!mapEquals(_stopPoints, stops)) return; // a newer set superseded this
    _cachedMarkers.removeWhere((m) => m.markerId.value.startsWith('stop_'));
    stops.forEach((n, p) {
      _cachedMarkers.add(
        Marker(
          markerId: MarkerId('stop_$n'),
          position: p,
          icon: icons[n]!,
          anchor: MapMarkers.pinAnchor,
          zIndexInt: 3,
        ),
      );
    });
    notifyListeners();
  }

  Map<int, LatLng> _stopPoints = const {};

  void clearStopMarkers() {
    _stopPoints = const {};
    _cachedMarkers.removeWhere((m) => m.markerId.value.startsWith('stop_'));
    notifyListeners();
  }

  /// The passenger's live position (blue person). Show it only when it is
  /// more than 40 m from the pickup pin; otherwise the pickup pin is enough.
  Future<void> setPassengerMarker(LatLng? point) async {
    final pickup = _pickupPoint;
    final away =
        point != null &&
        pickup != null &&
        Geolocator.distanceBetween(
              point.latitude,
              point.longitude,
              pickup.latitude,
              pickup.longitude,
            ) >
            40;
    if (!away) {
      clearPassengerMarker();
      return;
    }
    _passengerPoint = point;
    final icon = await MapMarkers.passenger();
    if (_passengerPoint != point) return; // cleared or moved while drawing
    _cachedMarkers.removeWhere((m) => m.markerId.value == 'passenger');
    _cachedMarkers.add(
      Marker(
        markerId: const MarkerId('passenger'),
        position: point,
        icon: icon,
        anchor: const Offset(0.5, 0.5),
        zIndexInt: 4,
      ),
    );
    notifyListeners();
  }

  LatLng? _passengerPoint;

  /// Removes the passenger's live marker, if present.
  void clearPassengerMarker() {
    _passengerPoint = null;
    _cachedMarkers.removeWhere((m) => m.markerId.value == 'passenger');
    notifyListeners();
  }

  Future<void> centerOnLocation(LatLng location) async {
    // Showing somewhere else (a request's pickup) — stop following the car
    // off-ride, as a drag would, or the next glide pulls the map back.
    if (!_carTrackingActive) _enterPreviewFree();
    if (_mapController != null) {
      await _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: location,
            zoom: 17.0,
            tilt: 60.0, // 3D Perspective
          ),
        ),
      );
    }
  }

  Future<void> fitBounds(
    LatLngBounds bounds, {
    double bottomInsetFraction = 0,
  }) async {
    // Already driving in the heading-up view (Start Ride after following to
    // the pickup, a passenger's route change): stay in it, as Google Maps
    // does on a reroute, instead of zooming out to an overview mid-drive.
    if (_carTrackingActive && _followCarCamera && _navCamEngaged) return;
    // Off-ride this is a ride request's preview. Like Google's route
    // preview it frees the map; otherwise the next glide of the follow
    // camera would pull the overview straight back to the car.
    if (!_carTrackingActive) _enterPreviewFree();
    if (_mapController != null) {
      // Small delay to ensure the map layout is complete before bounding
      await Future.delayed(const Duration(milliseconds: 300));
      // Driving view engaged while we waited: don't yank it back out.
      if (_carTrackingActive && _followCarCamera && _navCamEngaged) return;
      await _mapController!.animateCamera(
        CameraUpdate.newLatLngBounds(
          _boundsWithBottomInset(bounds, bottomInsetFraction),
          60.0,
        ),
      );
    }
  }

  static LatLngBounds _boundsWithBottomInset(
    LatLngBounds bounds,
    double bottomInsetFraction,
  ) {
    final inset = bottomInsetFraction.clamp(0.0, 0.7).toDouble();
    if (inset == 0) return bounds;

    const maxMercatorLatitude = 85.05112878;
    double mercatorY(double latitude) {
      final radians =
          latitude.clamp(-maxMercatorLatitude, maxMercatorLatitude) *
          math.pi /
          180;
      return 0.5 -
          math.log(math.tan(math.pi / 4 + radians / 2)) / (2 * math.pi);
    }

    double latitudeFromMercatorY(double y) {
      final boundedY = y.clamp(0.0, 1.0).toDouble();
      return (2 * math.atan(math.exp(math.pi * (1 - 2 * boundedY))) -
              math.pi / 2) *
          180 /
          math.pi;
    }

    final north = mercatorY(bounds.northeast.latitude);
    final south = mercatorY(bounds.southwest.latitude);
    final routeSpan = south - north;
    final longitudeSpan =
        (bounds.northeast.longitude - bounds.southwest.longitude).abs() / 360;
    final views = ui.PlatformDispatcher.instance.views;
    final view = views.isEmpty ? null : views.first;
    final aspectRatio = view != null && view.physicalSize.width > 0
        ? view.physicalSize.height / view.physicalSize.width
        : 2.0;
    final frameSpan = math.max(
      routeSpan / (1 - inset),
      longitudeSpan * aspectRatio,
    );
    final routeCenter = (north + south) / 2;
    final frameNorth = routeCenter - frameSpan * (1 - inset) / 2;
    final frameSouth = frameNorth + frameSpan;
    return LatLngBounds(
      southwest: LatLng(
        latitudeFromMercatorY(frameSouth),
        bounds.southwest.longitude,
      ),
      northeast: LatLng(
        latitudeFromMercatorY(frameNorth),
        bounds.northeast.longitude,
      ),
    );
  }
}
