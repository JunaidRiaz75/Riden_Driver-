import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/map/riden_map.dart';

import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/controllers/place_nav_controller.dart';
import 'package:riden_driver_app/models/demand_zone.dart';
import 'package:riden_driver_app/screens/demand_map/demand_hex.dart';
import 'package:riden_driver_app/screens/demand_map/demand_place_search.dart';
import 'package:riden_driver_app/screens/demand_map/navigate_here_sheet.dart';
import 'package:riden_driver_app/services/demand_map_service.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/place_search_service.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:riden_driver_app/widgets/place_nav_panel.dart';

/// Full-screen demand map: hexagon tiles coloured by demand and Thrust
/// (hottest at each zone's centre), a 1–3 bolt badge on each hotspot and no
/// text on the map; a drag-up "Demand near you" list (busiest first, live
/// age, legend) with a Navigate button. Polls the backend every 60 s with
/// the driver's current GPS.
///
/// Search, a zone tap or a long-press offers "Navigate here" (in-app, on the
/// home map — PlaceNavController) or the driver's own maps app.
class DemandMapScreen extends StatefulWidget {
  const DemandMapScreen({super.key});

  static const Duration pollEvery = Duration(seconds: 60);

  @override
  State<DemandMapScreen> createState() => _DemandMapScreenState();
}

class _DemandMapScreenState extends State<DemandMapScreen> {
  static const double _kSheetInitial = 0.22;
  // The zone sheet's current height (fraction of the screen): the Mapbox
  // logo sits just above it.
  double _sheetExtent = _kSheetInitial;
  RidenMapController? _map;
  DemandMapResult _result = DemandMapResult.empty;
  DateTime? _fetchedAt;
  bool _loading = true;
  String? _error;
  Timer? _poll;
  Timer? _tick;
  Set<Polygon> _hexes = {};
  Set<Marker> _markers = {};
  // Opens on the driver: the home map's live position (or the location
  // controller's) is known synchronously, so the first frame is already
  // there instead of on the Winnipeg fallback.
  LatLng? _me = _knownPosition();
  final PlaceSearchService _places = PlaceSearchService();

  /// Half-width of the area around the driver the map frames (zones further
  /// out, up to the server's 50 km, widen it).
  static const double _surroundKm = 25;

  static LatLng? _knownPosition() {
    final cached = MapCacheService().cachedLocation;
    if (cached != null && (cached.latitude != 0 || cached.longitude != 0)) {
      return cached;
    }
    if (Get.isRegistered<LocationController>()) {
      final p = Get.find<LocationController>().currentPosition;
      if (p != null) return LatLng(p.latitude, p.longitude);
    }
    return null;
  }
  Marker? _pin;

  @override
  void initState() {
    super.initState();
    _refresh();
    _poll = Timer.periodic(DemandMapScreen.pollEvery, (_) => _refresh());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  bool? _drawnDark;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The theme flipped while the screen is open: redraw the tiles and
    // badges in the other map's shades.
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (_drawnDark != null && _drawnDark != dark && _fetchedAt != null) {
      _draw(_result).then((_) {
        if (mounted) setState(() {});
      });
    }
    _drawnDark = dark;
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    _map?.dispose();
    _places.close();
    super.dispose();
  }

  Future<LatLng?> _position() async {
    try {
      final known = _knownPosition();
      if (known != null) return known;
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      );
      return LatLng(pos.latitude, pos.longitude);
    } catch (_) {
      return _me;
    }
  }

  Future<void> _refresh() async {
    final me = await _position();
    if (me == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Turn on location to see demand near you.';
        });
      }
      return;
    }
    _me = me;
    try {
      final token = Get.isRegistered<AuthController>()
          ? Get.find<AuthController>().token.value
          : '';
      // The backend now filters zones to within 50 km of the driver's
      // position itself (GET /drivers/demand-map takes lat/lng and applies
      // the radius server-side), so the response is used as-is — no
      // separate frontend distance filter.
      final result = await DemandMapService.fetch(token, lat: me.latitude, lng: me.longitude);
      await _draw(result);
      if (!mounted) return;
      setState(() {
        _result = result;
        _fetchedAt = DateTime.now();
        _loading = false;
        _error = null;
      });
      // First draw only (guarded inside): frame the driver's surroundings
      // and the zones — also with no zones, so the map never stays on the
      // fallback city.
      _fitAll(me, result.zones);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load demand right now.';
      });
      // Still show the driver's surroundings, not the fallback city.
      _fitAll(me, const []);
    }
  }

  bool _framed = false;
  // The style has loaded: a camera move before it is undone when the map
  // opens on its initial camera (the zones fit used to be lost that way).
  bool _mapReady = false;

  void _fitAll(LatLng me, List<DemandZone> zones) {
    if (_framed || _map == null || !_mapReady) return;
    _framed = true;
    final b = DemandMapScreenFraming.bounds(me, zones, surroundKm: _surroundKm);
    // The search bar covers the top of the screen and the sheet the bottom:
    // stretch the frame both ways so the zones sit in the open map between.
    // A jump, not an animation: the map's switch to its idle viewport at
    // start-up cancels a camera animation still running.
    final span = b.northeast.latitude - b.southwest.latitude;
    _map!.moveCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(b.southwest.latitude - span * 0.35, b.southwest.longitude),
          northeast: LatLng(b.northeast.latitude + span * 0.2, b.northeast.longitude),
        ),
        32));
  }

  Future<void> _draw(DemandMapResult result) async {
    final dark = mounted && Theme.of(context).brightness == Brightness.dark;
    final hexes = <Polygon>{};
    for (final h in DemandHexGrid.build(result.zones)) {
      // The light map is pale: a deeper shade and a stronger fill there so
      // the tiles stand out (2026-12-16 owner: "a little darker").
      final c = dark ? h.colour : Color.lerp(h.colour, Colors.black, 0.12)!;
      hexes.add(Polygon(
        polygonId: PolygonId('hex-${h.key}'),
        points: h.corners,
        fillColor: c.withValues(alpha: (dark ? 0.42 : 0.52) + (dark ? 0.36 : 0.33) * h.heat),
        strokeColor: Colors.white.withValues(alpha: dark ? 0.22 : 0.6),
        strokeWidth: 1,
        consumeTapEvents: true,
        onTap: () => _offerZone(h.zone),
      ));
    }
    final markers = <Marker>{};
    for (final spot in DemandHexGrid.hotspots(result.zones)) {
      markers.add(Marker(
        markerId: MarkerId('bolts-${spot.zone.zoneId}'),
        position: spot.at,
        icon: await DemandBoltIcon.build(spot.bolts, DemandHeat.colour(spot.heat), dark: dark),
        anchor: const Offset(0.5, 0.5),
        zIndexInt: 3,
        onTap: () => _offerZone(spot.hottest),
      ));
    }
    _hexes = hexes;
    _markers = markers;
  }

  String? _distanceFromMe(double lat, double lng, {double? serverKm}) {
    final me = _me;
    final m = serverKm != null
        ? serverKm * 1000
        : me == null
            ? null
            : PlaceNavController.metresBetween(me, LatLng(lat, lng));
    return m == null ? null : '${formatNavDistance(m)} away';
  }

  /// The zone containing [p], if any (the busiest when zones overlap).
  DemandZone? _zoneAt(LatLng p) {
    DemandZone? best;
    for (final z in _result.zones) {
      final d = PlaceNavController.metresBetween(p, LatLng(z.centreLat, z.centreLng));
      if (d <= z.radiusM && (best == null || z.openRequests > best.openRequests)) best = z;
    }
    return best;
  }

  void _offerZone(DemandZone z) {
    _offer(
      PlaceNavTarget(name: z.zoneName, lat: z.centreLat, lng: z.centreLng),
      details: [
        '${z.levelLabel} demand',
        z.surgeLabel,
        '${z.openRequests} requests',
        _distanceFromMe(z.centreLat, z.centreLng, serverKm: z.distanceKm),
      ].whereType<String>().join(' · '),
      accent: z.colour,
    );
  }

  void _offerPoint(LatLng p, {String? name, String? subtitle}) {
    setState(() => _pin = Marker(markerId: const MarkerId('picked-place'), position: p));
    final zone = _zoneAt(p);
    _offer(
      PlaceNavTarget(
        name: name ?? 'Dropped pin',
        subtitle: subtitle,
        lat: p.latitude,
        lng: p.longitude,
      ),
      details: [
        if (zone != null) 'In ${zone.zoneName} · ${zone.levelLabel} demand',
        _distanceFromMe(p.latitude, p.longitude),
      ].whereType<String>().join(' · '),
      accent: zone?.colour,
    );
  }

  void _onPlacePicked(PlaceResult r) {
    final p = LatLng(r.lat!, r.lng!);
    _map?.animateCamera(CameraUpdate.newLatLngZoom(p, 14));
    _offerPoint(p, name: r.name, subtitle: r.address);
  }

  /// The "Navigate here" sheet; once in-app navigation starts, back to the
  /// home map where it runs.
  Future<void> _offer(PlaceNavTarget target, {String? details, Color? accent}) async {
    final nav = PlaceNavController.ensure();
    final started = await showNavigateHereSheet(
      context,
      target: target,
      details: details == null || details.isEmpty ? null : details,
      accent: accent,
      onNavigate: () => nav.start(target),
    );
    if (started && mounted) Get.back();
  }

  /// The sheet's live chip: how old the zones are.
  String get _updatedLabel {
    final at = _fetchedAt;
    if (at == null) return _loading ? 'Loading…' : 'Not updated';
    final s = DateTime.now().difference(at).inSeconds;
    return 'Live · ${s}s ago';
  }

  /// Fresh within two polls (a missed poll turns the dot amber).
  bool get _fresh {
    final at = _fetchedAt;
    return at != null &&
        DateTime.now().difference(at) < DemandMapScreen.pollEvery * 2;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Winnipeg only when the phone has no position at all yet.
    final start = _me ?? const LatLng(49.8951, -97.1384);
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: RidenMap(
              // About 25 km around the driver until the zones frame it.
              initialCameraPosition: CameraPosition(target: start, zoom: 10),
              myLocationEnabled: true,
              // Day / night map with the app theme, as on the home map.
              night: isDark,
              polygons: _hexes,
              markers: {..._markers, ?_pin},
              onLongPress: (p) => _offerPoint(p),
              onMapCreated: (c) => _map = c,
              idleViewportOnLoad: true,
              onStyleLoaded: () {
                _mapReady = true;
                if (_me != null && (_fetchedAt != null || _error != null)) {
                  _fitAll(_me!, _result.zones);
                }
              },
            ),
          ),
          if (_error != null)
            Positioned(
              top: 72,
              left: 16,
              right: 16,
              child: SafeArea(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(_error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          // Bottom sheet: zones sorted by open requests (busiest first)
          NotificationListener<DraggableScrollableNotification>(
            onNotification: (n) {
              if ((n.extent - _sheetExtent).abs() > 0.01) {
                setState(() => _sheetExtent = n.extent);
              }
              return false;
            },
            child: Align(
          // Tablets: the app's centred column (utils/tablet_layout.dart).
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: TabletLayout.sheetMaxWidth(context),
            height: double.infinity,
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: DraggableScrollableSheet(
            initialChildSize: _kSheetInitial,
            minChildSize: 0.12,
            maxChildSize: 0.8,
            builder: (context, controller) {
              final zones = [..._result.zones]
                ..sort((a, b) => b.openRequests.compareTo(a.openRequests));
              return Container(
                decoration: BoxDecoration(
                  color: isDark ? RidenColors.sheetBackground : Colors.white,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                  border: isDark
                      ? Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.06)))
                      : null,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
                      blurRadius: 30,
                      offset: const Offset(0, -8),
                    ),
                  ],
                ),
                child: RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    controller: controller,
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 5,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.2)
                                : const Color(0xFFDADCE5),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      _sheetHeader(isDark),
                      if (_loading || zones.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            _loading
                                ? 'Finding demand near you…'
                                : 'No demand zones in your area yet',
                            style: TextStyle(
                              color: isDark ? Colors.white60 : const Color(0xFF6B7083),
                              fontSize: 13,
                            ),
                          ),
                        )
                      else ...[
                        _legend(isDark),
                        for (final z in zones) _zoneTile(z, isDark),
                      ],
                    ],
                  ),
                ),
              );
            },
          )),
          ),
        ),
          ),
          // Back + place search: last, so the results list sits over the
          // sheet.
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _roundButton(
                    icon: Icons.arrow_back_ios_new_rounded,
                    onTap: () => Get.back(),
                    isDark: isDark,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DemandPlaceSearch(
                      service: _places,
                      near: () => _me == null ? null : (lat: _me!.latitude, lng: _me!.longitude),
                      onPicked: _onPlacePicked,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetHeader(bool isDark) {
    final dot = _fresh ? const Color(0xFF22C55E) : const Color(0xFFF59E0B);
    return Row(
      children: [
        Expanded(
          child: Text(
            'Demand near you',
            style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF14161F),
              fontSize: 18,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withValues(alpha: 0.07) : const Color(0xFFF1F2F6),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_fetchedAt != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: dot,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: dot.withValues(alpha: 0.3), spreadRadius: 3)],
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Text(
                _updatedLabel,
                style: TextStyle(
                  color: isDark ? Colors.white.withValues(alpha: 0.75) : const Color(0xFF4B5063),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _legend(bool isDark) {
    final style = TextStyle(
      color: isDark ? Colors.white60 : const Color(0xFF6B7083),
      fontSize: 12,
      fontWeight: FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 14),
      child: Row(
        children: [
          Text('Quiet', style: style),
          const SizedBox(width: 8),
          for (final v in DemandHeat.legend)
            Padding(
              padding: const EdgeInsets.only(right: 3),
              child: DemandHexTile(heat: v, size: 16),
            ),
          const SizedBox(width: 5),
          Text('Busy', style: style),
        ],
      ),
    );
  }

  Widget _zoneTile(DemandZone z, bool isDark) {
    final tp = isDark ? Colors.white : const Color(0xFF14161F);
    final ts = isDark ? Colors.white60 : const Color(0xFF6B7083);
    final heat = DemandHeat.heat(z);
    final thrust = z.surgeMultiplier > 1.0;
    final distance = z.distanceKm != null ? ' · ${z.distanceKm!.toStringAsFixed(1)} km' : '';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _offerZone(z),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF6F7FA),
            borderRadius: BorderRadius.circular(18),
            border: isDark ? Border.all(color: Colors.white.withValues(alpha: 0.06)) : null,
          ),
          child: Row(
            children: [
              DemandHexTile(heat: heat, bolts: DemandHeat.bolts(z)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      z.zoneName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: tp, fontWeight: FontWeight.w600, fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          if (thrust)
                            TextSpan(
                              text: z.surgeLabel,
                              style: TextStyle(
                                color: DemandHeat.colour(heat),
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          else
                            const TextSpan(text: 'No Thrust'),
                          TextSpan(
                            text: ' · ${z.openRequests} request${z.openRequests == 1 ? '' : 's'}'
                                '$distance',
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: ts, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Semantics(
                button: true,
                label: 'Navigate to ${z.zoneName}',
                child: GestureDetector(
                  onTap: () => _offerZone(z),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: RidenColors.primaryBlue,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: RidenColors.primaryBlue.withValues(alpha: 0.35),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.navigation_rounded, color: Colors.white, size: 20),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _roundButton({required IconData icon, required VoidCallback onTap, required bool isDark}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xEB1C1A40) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: isDark ? Border.all(color: Colors.white.withValues(alpha: 0.08)) : null,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Icon(icon, size: 20, color: isDark ? Colors.white : const Color(0xFF14161F)),
      ),
    );
  }
}

/// Where the demand map opens (2026-11-29; 2026-12-16 hexagons).
abstract final class DemandMapScreenFraming {
  /// Around the driver when there are zones: the hexagons need a city view,
  /// not 25 km of countryside.
  static const double zonePadKm = 2;

  /// The driver ± [surroundKm] with no zones; with zones the driver ±
  /// [zonePadKm], widened to take in every zone (with its radius) the
  /// server returned.
  static LatLngBounds bounds(LatLng me, List<DemandZone> zones,
      {double surroundKm = 25}) {
    final usable = zones.where((z) => !(z.centreLat == 0 && z.centreLng == 0));
    if (usable.isNotEmpty) surroundKm = zonePadKm;
    final dLat = surroundKm / 111.0;
    final dLng = surroundKm / (111.0 * math.cos(me.latitude * math.pi / 180));
    double minLat = me.latitude - dLat, maxLat = me.latitude + dLat;
    double minLng = me.longitude - dLng, maxLng = me.longitude + dLng;
    for (final z in usable) {
      final d = z.radiusM / 111000.0;
      minLat = [minLat, z.centreLat - d].reduce((a, b) => a < b ? a : b);
      maxLat = [maxLat, z.centreLat + d].reduce((a, b) => a > b ? a : b);
      minLng = [minLng, z.centreLng - d].reduce((a, b) => a < b ? a : b);
      maxLng = [maxLng, z.centreLng + d].reduce((a, b) => a > b ? a : b);
    }
    return LatLngBounds(southwest: LatLng(minLat, minLng), northeast: LatLng(maxLat, maxLng));
  }
}
