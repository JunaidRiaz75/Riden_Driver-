import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/map/riden_map.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/models/demand_zone.dart';
import 'package:riden_driver_app/services/demand_heatmap_service.dart';
import 'package:riden_driver_app/services/demand_map_service.dart';
import 'package:riden_driver_app/services/external_nav.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/thrust_zone_service.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/widgets/sos/sos_button.dart';
import 'package:riden_driver_app/widgets/thrust_zone_icon.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

class RidenMapView extends StatefulWidget {
  final double? initialLat;
  final double? initialLng;
  final double? mapHeight;
  final bool showSosButton;
  final double ornamentBottomMargin;

  const RidenMapView({
    super.key,
    this.initialLat,
    this.initialLng,
    this.mapHeight,
    this.showSosButton = false,
    this.ornamentBottomMargin = 16,
  });

  @override
  State<RidenMapView> createState() => _RidenMapViewState();
}

class _RidenMapViewState extends State<RidenMapView> {
  RidenMapController? _mapController;
  LatLng? _currentLocation;
  StreamSubscription<Position>? _positionStream;
  // Last known travel bearing — keeps the car pointed the right way when a
  // GPS fix arrives without a heading (simulators report -1). Starts from
  // the car's current heading: starting at 0 turned the car to face north
  // every time this view was rebuilt (home screen, compliance screen, …).
  double _lastHeading = MapCacheService().carHeading;
  // Where _lastHeading was last set; movement is measured from here.
  LatLng? _headingAnchor;

  // Demand heatmap feature flag. OFF for now pending sign-off — flip to true to
  // ship it (the on-map toggle and layer both come back automatically). The
  // layer is fed by the real GET /drivers/demand-map zones.
  static const bool _demandEnabled = false;

  // Demand heatmap: on by default so the driver can see where rides cluster.
  bool _showDemand = true;
  String _demandKey = '';
  DateTime? _demandFetchedAt;
  bool _demandLoading = false;
  List<WeightedLatLng> _demandPoints = const [];
  // The API caches the map for 60 s, so asking more often gains nothing.
  static const Duration _demandRefresh = Duration(seconds: 60);

  // Camera position shown until GPS resolves (a Riden market, camera only).
  static const LatLng _fallback = MapCacheService.cameraFallback;

  // Active Thrust zones — highlighted earnings geofences with the
  // lightning/battery icon anchored on each center. Refreshed every minute.
  Set<Marker> _thrustMarkers = {};
  Set<Circle> _thrustCircles = {};
  Set<Polygon> _thrustPolygons = {};
  Timer? _thrustTimer;

  /// Demand points around [c]: the last fetched set, refreshed from
  /// GET /drivers/demand-map when the driver has moved to a new ~1 km area
  /// or the last answer is older than [_demandRefresh]. A failed fetch
  /// keeps the previous points (or none) — nothing is made up.
  List<WeightedLatLng> _demandFor(LatLng c) {
    final key = '${(c.latitude * 100).round()}_${(c.longitude * 100).round()}';
    final at = _demandFetchedAt;
    final stale = at == null || DateTime.now().difference(at) > _demandRefresh;
    if (!_demandLoading && (key != _demandKey || stale)) {
      _demandKey = key;
      _loadDemand(c);
    }
    return _demandPoints;
  }

  Future<void> _loadDemand(LatLng c) async {
    if (!Get.isRegistered<AuthController>()) return;
    _demandLoading = true;
    _demandFetchedAt = DateTime.now();
    try {
      final token = Get.find<AuthController>().token.value;
      final result = await DemandMapService.fetch(
        token,
        lat: c.latitude,
        lng: c.longitude,
      );
      final points = DemandHeatmapService.pointsFromZones(result.zones);
      if (mounted) setState(() => _demandPoints = points);
    } catch (e) {
      debugPrint('⚠️ Demand map fetch failed: $e');
    } finally {
      _demandLoading = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _initializeFromCache();
    _startLocationTracking();
    MapCacheService().addListener(_onMapCacheUpdated);
    _refreshThrustZones();
    // 20 s cadence (matches the ops console): operator on/off, pins and
    // auto-engine changes reach the driver's map within one tick, and a
    // switched-off Thrust clears just as fast.
    _thrustTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _refreshThrustZones(),
    );
  }

  Future<void> _refreshThrustZones() async {
    try {
      // Thrust zones (surge/demand boundaries) help a driver decide WHERE
      // to go looking for rides — irrelevant once already navigating an
      // accepted ride, and the market-boundary polygon's edge can run
      // along the same roads the live route does, visually reading as the
      // navigation route randomly changing color as the demand tier
      // shifts. Skip fetching/building it entirely while actively tracking.
      if (MapCacheService().isCarTrackingActive) return;
      if (!Get.isRegistered<AuthController>()) return;
      final token = Get.find<AuthController>().token.value;
      final feed = await ThrustZoneService.fetch(token);
      final markers = <Marker>{};
      final circles = <Circle>{};
      final polygons = <Polygon>{};
      // Market-wide Thrust: highlight the whole service area in the tier
      // color with the bolt glyph at city center — console parity.
      final mt = feed.marketThrust;
      if (mt != null && mt.multiplier > 1 && mt.boundary.length > 2) {
        final tierColor = ThrustZoneIcon.colorFor(mt.multiplier);
        polygons.add(
          Polygon(
            polygonId: const PolygonId('thrust_market'),
            points: mt.boundary.map((p) => LatLng(p[1], p[0])).toList(),
            strokeColor: tierColor,
            strokeWidth: 3,
            fillColor: tierColor.withValues(alpha: 0.10),
          ),
        );
        if (mt.centerLat != null && mt.centerLng != null) {
          markers.add(
            Marker(
              markerId: const MarkerId('thrust_market'),
              position: LatLng(mt.centerLat!, mt.centerLng!),
              anchor: const Offset(0.5, 0.5),
              zIndexInt: 4,
              icon: await ThrustZoneIcon.build(mt.multiplier),
              infoWindow: InfoWindow(
                title: 'Thrust ${DemandZone.formatMultiplier(mt.multiplier)}×',
                snippet: mt.reason,
              ),
            ),
          );
        }
      }
      for (final z in feed.zones) {
        final pos = LatLng(z.lat, z.lng);
        final tierColor = ThrustZoneIcon.colorFor(z.multiplier);
        circles.add(
          Circle(
            circleId: CircleId('thrust_${z.id}'),
            center: pos,
            radius: z.radiusMeters,
            strokeColor: tierColor,
            strokeWidth: 2,
            // Escalating highlight: same tier color at ~18% opacity.
            fillColor: tierColor.withValues(alpha: 0.18),
          ),
        );
        markers.add(
          Marker(
            markerId: MarkerId('thrust_${z.id}'),
            position: pos,
            anchor: const Offset(0.5, 1),
            zIndexInt: 4,
            icon: await ThrustZoneIcon.build(z.multiplier),
            infoWindow: InfoWindow(
              title: z.name,
              snippet:
                  '${DemandZone.formatMultiplier(z.multiplier)}× earnings in this zone',
            ),
          ),
        );
      }
      if (!mounted) return;
      setState(() {
        _thrustMarkers = markers;
        _thrustCircles = circles;
        _thrustPolygons = polygons;
      });
    } catch (e) {
      debugLog('thrust zones refresh failed: $e');
    }
  }

  void _onMapCacheUpdated() {
    if (mounted) setState(() {});
  }

  // Where each finger on the map went down. A drag or pinch past the touch
  // slop is the driver taking the map over, and — as in Google Maps — any
  // such pan drops the follow camera until they tap recenter.
  //
  // This used to be inferred from onCameraMove (zoom < 15.5 or camera
  // > 160 m from the car), which fires for the app's OWN camera moves too:
  // fitBounds on every route draw zooms out past 15.5, so the heading-up
  // view switched itself off before the driver touched anything. And once
  // following, the chase cam re-aims every 50 ms, so a real drag could
  // never get 160 m away — the driver couldn't pan off at all.
  //
  // One finger dragging is the driver taking the map over (follow off, and the
  // map returns to the car after a few idle seconds). Two or more fingers is a
  // pinch / rotate / tilt — adjusting the view while still driving — which used
  // to be treated as a drag too: follow switched off, the car drove off the
  // screen, and the zoom was lost on recenter.
  final Map<int, Offset> _touchStarts = {};
  bool _multiTouch = false; // 2+ fingers down in this gesture
  bool _freedThisGesture = false;
  bool _fingerDragged = false;

  void _onPointerDown(PointerDownEvent e) {
    _touchStarts[e.pointer] = e.position;
    final cache = MapCacheService();
    if (_touchStarts.length >= 2 && !_multiTouch) {
      _multiTouch = true;
      cache.beginMultiTouch();
    }
    cache.userTouchedMap();
  }

  void _onPointerMove(PointerMoveEvent e) {
    final start = _touchStarts[e.pointer];
    if (start == null || (e.position - start).distance < kTouchSlop) return;
    _fingerDragged = true;
    final cache = MapCacheService();
    cache.userTouchedMap();
    if (_multiTouch || _freedThisGesture) return;
    _freedThisGesture = true;
    cache.setFollowCarCamera(false, byUser: true);
  }

  void _onPointerEnd(PointerEvent e) {
    if (_touchStarts.remove(e.pointer) == null) return;
    final cache = MapCacheService();
    cache.userTouchedMap();
    if (_touchStarts.isNotEmpty) return; // still a finger down
    if (_multiTouch) {
      cache.endMultiTouch(); // pinch over: keep the zoom it reached
    } else if (!_fingerDragged) {
      // A tap — e.g. half of a double-tap zoom. Hold the follow camera while
      // the zoom animates, so the next tick keeps following at the new zoom
      // instead of cancelling it.
      cache.holdCamera(const Duration(milliseconds: 450));
    }
    _multiTouch = false;
    _freedThisGesture = false;
    _fingerDragged = false;
  }

  /// The recenter button's glyph shows the camera mode, as Google Maps' does:
  /// hollow while the map is free, filled while following north-up, and the
  /// navigation arrow while following heading-up.
  static IconData _recenterIcon(CarCameraMode mode) => switch (mode) {
    CarCameraMode.free => Icons.location_searching,
    CarCameraMode.follow => Icons.my_location,
    CarCameraMode.followHeading => Icons.navigation,
  };

  Future<void> _startLocationTracking() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return;
      }
      if (!mounted) return;

      // Seed the icon from a real fix immediately. Waiting only for the
      // platform stream can leave a newly mounted map with no marker.
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationController.streamSettings,
      ).timeout(const Duration(seconds: 12));
      _applyPosition(position);

      if (!mounted) return;
      _positionStream?.cancel();
      _positionStream =
          Geolocator.getPositionStream(
            locationSettings: LocationController.streamSettings,
          ).listen(
            _applyPosition,
            onError: (Object e) {
              debugLog('⚠️ [RidenMapView] location stream error: $e');
            },
            cancelOnError: false,
          );
    } catch (e) {
      debugLog('⚠️ [RidenMapView] location tracking unavailable: $e');
    }
  }

  void _applyPosition(Position position) {
    if (!mounted ||
        !position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude < -90 ||
        position.latitude > 90 ||
        position.longitude < -180 ||
        position.longitude > 180) {
      return;
    }
    final maxDisplayAccuracy = kIsWeb ? 500.0 : 100.0;
    if (!position.accuracy.isFinite ||
        position.accuracy < 0 ||
        position.accuracy > maxDisplayAccuracy) {
      debugLog(
        '⚠️ [RidenMapView] ignoring inaccurate GPS fix: '
        '${position.accuracy.toStringAsFixed(1)} m',
      );
      return;
    }
    final age = DateTime.now().difference(position.timestamp).abs();
    if (age > const Duration(seconds: 60)) {
      debugLog(
        '⚠️ [RidenMapView] ignoring stale GPS fix: '
        '${age.inSeconds}s old',
      );
      return;
    }

    final loc = LatLng(position.latitude, position.longitude);
    final anchor = _headingAnchor ??= loc;
    final fromAnchor = Geolocator.distanceBetween(
      anchor.latitude,
      anchor.longitude,
      loc.latitude,
      loc.longitude,
    );
    final moving = position.speed > 0 ? position.speed >= 1.0 : fromAnchor > 15;
    if (moving) {
      if (position.heading > 0) {
        _lastHeading = position.heading;
      } else if (fromAnchor > 5) {
        _lastHeading =
            (Geolocator.bearingBetween(
                  anchor.latitude,
                  anchor.longitude,
                  loc.latitude,
                  loc.longitude,
                ) +
                360) %
            360;
      }
      _headingAnchor = loc;
    }
    setState(() => _currentLocation = loc);

    final mapCache = MapCacheService();
    if (!mapCache.isCarTrackingActive) {
      mapCache.updateLocation(loc, heading: _lastHeading);
      unawaited(
        mapCache.glideCarToExactLocation(
          loc,
          heading: _lastHeading,
          speedMps: position.speed,
          accuracyM: position.accuracy,
        ),
      );
    }
  }

  @override
  void dispose() {
    // A pinch interrupted by the map going away must not leave the follow
    // camera frozen (the flag lives in the shared service).
    MapCacheService().endMultiTouch();
    _thrustTimer?.cancel();
    _positionStream?.cancel();
    MapCacheService().removeListener(_onMapCacheUpdated);
    MapCacheService().clearController(_mapController);
    super.dispose();
  }

  Future<void> _initializeFromCache() async {
    try {
      final mapCache = MapCacheService();
      if (mapCache.isLocationInitialized || mapCache.initializeAttempted) {
        if (mounted) setState(() => _currentLocation = mapCache.cachedLocation);
      } else {
        await mapCache.initializeMapCache();
        if (mounted) setState(() => _currentLocation = mapCache.cachedLocation);
      }
      if (_currentLocation != null) {
        // Show the car immediately at the cached position (before the first
        // live GPS fix arrives).
        await mapCache.setDriverCarMarker(
          _currentLocation!,
          heading: _lastHeading,
        );
      }

      // Animate camera to real location once map controller is available
      await Future.delayed(const Duration(milliseconds: 600));
      if (mounted && _currentLocation != null && _mapController != null) {
        _mapController!.animateCamera(
          CameraUpdate.newLatLng(_currentLocation!),
        );
      }
    } catch (e) {
      debugLog('❌ Error initializing from cache: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    // Always render the map — never show a black loading screen.
    // Use the real GPS location if available, otherwise the fallback coords.
    final target =
        _currentLocation ??
        LatLng(
          widget.initialLat ?? _fallback.latitude,
          widget.initialLng ?? _fallback.longitude,
        );

    final demandPoints = (_demandEnabled && _showDemand)
        ? _demandFor(target)
        : const <WeightedLatLng>[];
    // A quiet market (no zones with open requests) draws no layer at all.
    final heatmap = demandPoints.isEmpty
        ? null
        : Heatmap(
            data: demandPoints,
            gradient: DemandHeatmapService.gradient,
            radiusPx: 50,
            opacity: 0.72,
          );

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mapControlsBottom = math.max(
      150.0,
      MapCacheService().mapSheetExtent * MediaQuery.of(context).size.height +
          16,
    );
    final showRideMapOptions =
        MapCacheService().isCarTrackingActive &&
        MapCacheService().mapSheetExtent <= 0.5 &&
        MediaQuery.of(context).size.height - (mapControlsBottom + 64 + 204) >
            190;
    return Stack(
      children: [
        Listener(
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerEnd,
          onPointerCancel: _onPointerEnd,
          child: RidenMap(
            onMapCreated: (controller) async {
              _mapController = controller;
              MapCacheService().setController(controller);
              debugLog('✅ Map controller initialized (RidenMapView)');
              await Future.delayed(const Duration(milliseconds: 300));
              if (_currentLocation != null && mounted) {
                _mapController!.animateCamera(
                  CameraUpdate.newLatLng(_currentLocation!),
                );
              }
            },
            initialCameraPosition: CameraPosition(target: target, zoom: 15),
            // The badge's arrow and follow camera's zoom use the map's real
            // camera.
            onCameraMove: MapCacheService().onCameraMoved,
            // Dark app theme = the style's night light preset.
            night: MapCacheService().isNightMap,
            ornamentBottomMargin: widget.ornamentBottomMargin,
            markers: {
              ...MapCacheService().cachedMarkers,
              if (!MapCacheService().isCarTrackingActive) ..._thrustMarkers,
            },
            circles: {
              ...MapCacheService().cachedCircles,
              if (!MapCacheService().isCarTrackingActive) ..._thrustCircles,
            },
            // Thrust-zone (surge/demand) overlays — hidden while actively
            // navigating an accepted ride; see _refreshThrustZones() above
            // for why. This render-time check is the hard guarantee: even
            // stale data fetched just before the ride started won't show.
            polygons: MapCacheService().isCarTrackingActive
                ? const {}
                : _thrustPolygons,
            polylines: MapCacheService().cachedPolylines,
            heatmap: heatmap,
            // No basemap traffic layer: the app's own route line
            // (RouteGradient: blue/amber/red, never green) is the one traffic
            // signal shown.
          ),
        ),

        // Keep map options and recentering in one column; SOS stays opposite
        // them and both placements follow the sheet edge as it moves.
        if (widget.showSosButton)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            left: SosButton.edgeInset,
            bottom: mapControlsBottom,
            child: const SosButton(),
          ),
        AnimatedPositioned(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          right: 16,
          bottom: mapControlsBottom,
          child: SizedBox(
            width: 52,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (showRideMapOptions) ...[
                  _RideMapOptions(isDark: isDark),
                  const SizedBox(height: 12),
                ],
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: MapCacheService().onRecenterPressed,
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF100D30) : Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: const [
                          BoxShadow(color: Colors.black26, blurRadius: 8),
                        ],
                      ),
                      child: Icon(
                        _recenterIcon(MapCacheService().cameraMode),
                        color: isDark ? Colors.white : const Color(0xFF3F51B5),
                        size: 25,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Demand-heatmap toggle — sits on the map, clear of the top bar and
        // the bottom sheets. Hidden while the feature flag is off.
        if (_demandEnabled)
          Positioned(
            right: 14,
            top: MediaQuery.of(context).size.height * 0.20,
            child: _DemandToggle(
              active: _showDemand,
              onTap: () => setState(() => _showDemand = !_showDemand),
            ),
          ),
      ],
    );
  }
}

/// The ride's map options, one column of small round buttons.
class _RideMapOptions extends StatelessWidget {
  const _RideMapOptions({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final cache = MapCacheService();
    final bg = isDark ? const Color(0xFF100D30) : Colors.white;
    final fg = isDark ? Colors.white : const Color(0xFF3F51B5);
    final on = const Color(0xFF4A54E5);
    final showZoomButtons = cache.mapSheetExtent == 0;

    Widget button({
      required IconData icon,
      required String tip,
      required VoidCallback onTap,
      bool active = false,
    }) {
      return Tooltip(
        message: tip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: active ? on : bg,
                shape: BoxShape.circle,
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 8),
                ],
              ),
              child: Icon(icon, color: active ? Colors.white : fg, size: 22),
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showZoomButtons) ...[
          button(
            icon: Icons.add_rounded,
            tip: 'Zoom in',
            onTap: () => cache.zoomBy(1),
          ),
          const SizedBox(height: 8),
          button(
            icon: Icons.remove_rounded,
            tip: 'Zoom out',
            onTap: () => cache.zoomBy(-1),
          ),
          const SizedBox(height: 12),
        ],
        button(
          icon: Icons.route_rounded,
          tip: cache.isRouteOverview
              ? 'Back to driving view'
              : 'Route overview',
          active: cache.isRouteOverview,
          onTap: cache.toggleRouteOverview,
        ),
        const SizedBox(height: 8),
        button(
          icon: Icons.near_me_rounded,
          tip: 'Open in a navigation app',
          onTap: () {
            final target = Get.find<TrackingService>().currentTarget;
            if (target == null) return;
            ExternalNav.showSheet(
              context,
              lat: target.point.latitude,
              lng: target.point.longitude,
              targetLabel: target.label,
            );
          },
        ),
      ],
    );
  }
}

/// Small round button that toggles the demand heatmap on/off.
class _DemandToggle extends StatelessWidget {
  const _DemandToggle({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(
                  color: active
                      ? const Color(0xFFFF7A00)
                      : (isDark ? Colors.white24 : Colors.black12),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                Icons.local_fire_department,
                size: 24,
                color: active
                    ? const Color(0xFFFF4419)
                    : (isDark ? Colors.white54 : Colors.black38),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.black.withValues(alpha: 0.55)
                : Colors.white.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'Demand',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
        ),
      ],
    );
  }
}
