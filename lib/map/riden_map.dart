import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mb;

import 'map_overlay_style.dart';
import 'map_types.dart';
import 'mapbox_config.dart';
import 'riden_map_controller.dart';

import 'mapbox_attribution_compact_stub.dart'
    if (dart.library.js_interop) 'mapbox_attribution_compact_web.dart'
    as web_attribution;

export 'map_types.dart';
export 'riden_map_controller.dart';

/// The app's one map widget: Mapbox underneath, the Riden "Faded" style, and
/// the app's own overlays (markers, route lines, zone circles/polygons, the
/// demand heatmap) passed in as plain sets like Google's GoogleMap took them.
///
/// Day / night is the Standard style's light preset ([night]). Without a
/// Mapbox token (no --dart-define) it shows a "Map unavailable" panel.
class RidenMap extends StatefulWidget {
  const RidenMap({
    super.key,
    required this.initialCameraPosition,
    this.onMapCreated,
    this.onCameraMove,
    this.onTap,
    this.onLongPress,
    this.onStyleLoaded,
    this.idleViewportOnLoad = false,
    this.markers = const <Marker>{},
    this.polylines = const <Polyline>{},
    this.circles = const <Circle>{},
    this.polygons = const <Polygon>{},
    this.heatmap,
    this.night = false,
    this.myLocationEnabled = false,
    this.ornamentBottomMargin = 16,
    this.scrollGesturesEnabled = true,
    this.zoomGesturesEnabled = true,
    this.rotateGesturesEnabled = true,
    this.tiltGesturesEnabled = true,
  });

  final CameraPosition initialCameraPosition;
  final void Function(RidenMapController controller)? onMapCreated;
  final void Function(CameraPosition position)? onCameraMove;

  /// A tap on the map itself (not on a marker).
  final void Function(LatLng point)? onTap;
  final void Function(LatLng point)? onLongPress;

  /// The map's style has loaded and the overlays are on it. A camera move
  /// made before this can be lost: the map opens on [initialCameraPosition]
  /// when the style arrives.
  final VoidCallback? onStyleLoaded;

  /// Leave the opening camera viewport for an idle one once the style has
  /// loaded. The opening viewport keeps re-applying its camera (with the
  /// location dot on, each fix put the demand map back on its opening view),
  /// so a screen that frames the map itself turns this on and moves the
  /// camera from [onStyleLoaded]. The switch cancels a camera animation in
  /// progress, so it is off by default.
  final bool idleViewportOnLoad;
  final Set<Marker> markers;
  final Set<Polyline> polylines;
  final Set<Circle> circles;
  final Set<Polygon> polygons;
  final Heatmap? heatmap;
  final bool night;

  /// Mapbox's own blue location dot (its own location provider, not the
  /// app's geolocator stream).
  final bool myLocationEnabled;
  final double ornamentBottomMargin;
  final bool scrollGesturesEnabled;
  final bool zoomGesturesEnabled;
  final bool rotateGesturesEnabled;
  final bool tiltGesturesEnabled;

  @override
  State<RidenMap> createState() => _RidenMapState();
}

class _RidenMapState extends State<RidenMap> {
  mb.MapboxMap? _map;
  RidenMapController? _controller;
  late final mb.CameraViewportState _initialViewport;
  // [_initialViewport]; idle after the style loads with [idleViewportOnLoad].
  late mb.ViewportState _viewport;
  double _dpr = 3;

  bool _styleReady = false;
  bool _syncing = false;
  bool _dirty = false;
  final Map<String, String> _pushed = {}; // source id -> last GeoJSON sent
  final Set<String> _images = {}; // icon ids registered with this style
  final Set<String> _dashLayers = {};
  String? _heatLayerSpec;
  Set<Polyline>? _linesIn;
  // Last heatmap pushed; [_unpushed] until the first push on this style.
  Object? _heatIn = _unpushed;
  static const Object _unpushed = Object();

  // Info window of the last tapped marker, and where it is on screen.
  Marker? _info;
  Offset? _infoAt;

  @override
  void initState() {
    super.initState();
    final c = widget.initialCameraPosition;
    _initialViewport = mb.CameraViewportState(
      center: RidenMapController.point(c.target),
      zoom: c.zoom - RidenMapController.zoomOffset,
      bearing: c.bearing,
      pitch: c.tilt,
    );
    _viewport = _initialViewport;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!kIsWeb) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        web_attribution.forceCompactAttributions(
          marginBottom: widget.ornamentBottomMargin,
        );
      }
    });
  }

  @override
  void didUpdateWidget(covariant RidenMap old) {
    super.didUpdateWidget(old);
    if (old.night != widget.night) _applyLightPreset();
    if (old.myLocationEnabled != widget.myLocationEnabled ||
        old.scrollGesturesEnabled != widget.scrollGesturesEnabled ||
        old.zoomGesturesEnabled != widget.zoomGesturesEnabled ||
        old.rotateGesturesEnabled != widget.rotateGesturesEnabled ||
        old.tiltGesturesEnabled != widget.tiltGesturesEnabled) {
      _applySettings();
    }
    if (old.ornamentBottomMargin != widget.ornamentBottomMargin) {
      _applyOrnaments();
    }
    final info = _info;
    if (info != null && !widget.markers.contains(info)) _hideInfo();
    _scheduleSync();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  // ── Map set-up ─────────────────────────────────────────────────────────

  void _onMapCreated(mb.MapboxMap map) {
    _map = map;
    // Android applies the `viewport` camera late; if the style loads first,
    // Mapbox jumps to the style's own default camera (Vancouver, zoom ~11,
    // tilted) instead. Setting the camera here, before the style and before
    // any screen moves it, makes the map open where the screen asked.
    final v = _initialViewport;
    unawaited(
      map
          .setCamera(
            mb.CameraOptions(
              center: v.center,
              zoom: v.zoom,
              bearing: v.bearing,
              pitch: v.pitch,
            ),
          )
          .catchError((Object e) => debugPrint('⚠️ [RidenMap] camera: $e')),
    );
    final controller = RidenMapController(map);
    _controller = controller;
    _applySettings();
    _applyOrnaments();
    map.addInteraction(
      mb.TapInteraction.onMap((ctx) {
        _hideInfo();
        widget.onTap?.call(RidenMapController.latLng(ctx.point));
      }),
      interactionID: 'riden-tap-map',
    );
    if (!kIsWeb) {
      map.addInteraction(
        mb.LongTapInteraction.onMap((ctx) {
          widget.onLongPress?.call(RidenMapController.latLng(ctx.point));
        }),
        interactionID: 'riden-longtap-map',
      );
    }
    widget.onMapCreated?.call(controller);
  }

  Future<void> _applySettings() async {
    final map = _map;
    if (map == null) return;
    try {
      final zoom = widget.zoomGesturesEnabled;
      await map.gestures.updateSettings(
        mb.GesturesSettings(
          scrollEnabled: widget.scrollGesturesEnabled,
          pinchToZoomEnabled: zoom,
          doubleTapToZoomInEnabled: zoom,
          doubleTouchToZoomOutEnabled: zoom,
          quickZoomEnabled: zoom,
          rotateEnabled: widget.rotateGesturesEnabled,
          pitchEnabled: widget.tiltGesturesEnabled,
        ),
      );
      // The app draws its own compass / recenter buttons; Google had no
      // scale bar.
      await map.compass.updateSettings(mb.CompassSettings(enabled: false));
      await map.scaleBar.updateSettings(mb.ScaleBarSettings(enabled: false));
      await map.location.updateSettings(
        mb.LocationComponentSettings(enabled: widget.myLocationEnabled),
      );
    } catch (e) {
      debugPrint('⚠️ [RidenMap] settings skipped: $e');
    }
  }

  /// The attribution (i): a soft grey instead of Mapbox's default blue.
  static const int _ornamentGrey = 0x99808890;

  Future<void> _applyOrnaments() async {
    final map = _map;
    if (map == null) return;
    final compactAttribution = kIsWeb;
    // Keep the Mapbox logo and attribution together at a fixed inset from the
    // bottom-left edge on every screen that uses this shared map widget.
    try {
      await map.logo.updateSettings(
        mb.LogoSettings(
          position: mb.OrnamentPosition.BOTTOM_LEFT,
          marginLeft: 20,
          marginBottom: widget.ornamentBottomMargin,
        ),
      );
      await map.attribution.updateSettings(
        mb.AttributionSettings(
          position: mb.OrnamentPosition.BOTTOM_LEFT,
          marginLeft: 108,
          marginBottom: widget.ornamentBottomMargin,
          iconColor: _ornamentGrey,
        ),
      );
      if (compactAttribution) {
        web_attribution.forceCompactAttributions(
          marginBottom: widget.ornamentBottomMargin,
        );
      }
    } catch (e) {
      debugPrint('⚠️ [RidenMap] ornaments skipped: $e');
    }
  }

  Future<void> _applyLightPreset() async {
    final map = _map;
    if (map == null || !_styleReady) return;
    try {
      await map.setStyleImportConfigProperty(
        MapboxConfig.basemapImport,
        'lightPreset',
        widget.night ? 'night' : 'day',
      );
    } catch (e) {
      debugPrint('⚠️ [RidenMap] light preset skipped: $e');
    }
  }

  Future<void> _onStyleLoaded(mb.StyleLoadedEventData _) async {
    final map = _map;
    if (map == null) return;
    _styleReady = true;
    _pushed.clear();
    _images.clear();
    _dashLayers.clear();
    _linesIn = null;
    _heatIn = _unpushed;
    await _applyLightPreset();
    try {
      final style = map;
      for (final id in [
        MapOverlayStyle.heatSource,
        MapOverlayStyle.fillSource,
        MapOverlayStyle.lineSource,
        for (final g in MapOverlayStyle.markerGroups)
          MapOverlayStyle.markerSource(g),
      ]) {
        await style.addStyleSource(id, MapOverlayStyle.sourceJson());
      }
      _heatLayerSpec = MapOverlayStyle.heatLayerJson(widget.heatmap);
      await style.addStyleLayer(_heatLayerSpec!, null);
      await style.addStyleLayer(MapOverlayStyle.fillLayerJson(), null);
      await style.addStyleLayer(MapOverlayStyle.fillStrokeLayerJson(), null);
      await style.addStyleLayer(MapOverlayStyle.lineLayerJson(), null);
      for (final g in MapOverlayStyle.markerGroups) {
        await style.addStyleLayer(MapOverlayStyle.markerLayerJson(g), null);
        map.addInteraction(
          mb.TapInteraction(
            mb.FeaturesetDescriptor(layerId: MapOverlayStyle.markerLayer(g)),
            (feature, _) => _onMarkerTap(feature.properties['id']),
          ),
          interactionID: 'riden-tap-markers-$g',
        );
      }
      map.addInteraction(
        mb.TapInteraction(
          mb.FeaturesetDescriptor(layerId: MapOverlayStyle.fillLayer),
          (feature, _) => _onFillTap(feature.properties['id']),
          // A zone under the finger still lets the map tap close a bubble.
          stopPropagation: false,
        ),
        interactionID: 'riden-tap-fills',
      );
    } catch (e) {
      debugPrint('⚠️ [RidenMap] overlay layers failed: $e');
    }
    _scheduleSync();
    if (mounted && widget.idleViewportOnLoad && _viewport is! mb.IdleViewportState) {
      setState(() => _viewport = const mb.IdleViewportState());
    }
    // After the frame, so the switch to idle (which cancels camera
    // animations) is already sent when a screen moves the camera.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onStyleLoaded?.call();
    });
  }

  // ── Overlay sync ───────────────────────────────────────────────────────

  void _scheduleSync() {
    _dirty = true;
    if (!_styleReady || _syncing) return;
    unawaited(_runSync());
  }

  Future<void> _runSync() async {
    _syncing = true;
    try {
      while (_dirty && mounted && _map != null) {
        _dirty = false;
        await _syncOnce(_map!);
      }
    } catch (e) {
      debugPrint('⚠️ [RidenMap] overlay sync failed: $e');
    } finally {
      _syncing = false;
    }
  }

  Future<void> _push(mb.MapboxMap map, String source, String json) async {
    if (_pushed[source] == json) return;
    _pushed[source] = json;
    await map.setStyleSourceProperty(source, 'data', json);
  }

  Future<void> _syncOnce(mb.MapboxMap map) async {
    final style = map;

    // Icons first: a marker must never point at an image the map lacks.
    final markers = widget.markers.where((m) => m.visible).toList();
    for (final m in markers) {
      final icon = m.effectiveIcon;
      if (_images.contains(icon.id)) continue;
      final prepared = await MapIconPreparer.prepare(icon, _dpr);
      await style.addImage(
        icon.id,
        prepared.scale,
        mb.StyleImage.bytes(prepared.png),
      );
      _images.add(icon.id);
    }
    Size sizeOf(MapIcon i) => MapIconPreparer.sizes[i.id] ?? const Size(0, 0);
    for (final g in MapOverlayStyle.markerGroups) {
      await _push(
        map,
        MapOverlayStyle.markerSource(g),
        MapOverlayStyle.markersJson(
          markers.where((m) => MapOverlayStyle.groupOf(m) == g),
          sizeOf,
        ),
      );
    }

    // A layer per dash pattern, under the solid lines.
    for (final l in widget.polylines) {
      final dashes = MapOverlayStyle.dashArray(l);
      if (dashes == null) continue;
      final key = MapOverlayStyle.dashKey(dashes);
      if (!_dashLayers.add(key)) continue;
      await style.addStyleLayer(
        MapOverlayStyle.dashLayerJson(key, dashes),
        mb.LayerPosition(below: MapOverlayStyle.lineLayer),
      );
    }
    // The route can be hundreds of points and the map view rebuilds on
    // every 50 ms car tick: re-encode only when the set itself changed.
    final lines = widget.polylines;
    if (!identical(lines, _linesIn)) {
      _linesIn = lines;
      await _push(
        map,
        MapOverlayStyle.lineSource,
        MapOverlayStyle.linesJson(lines),
      );
    }
    await _push(
      map,
      MapOverlayStyle.fillSource,
      MapOverlayStyle.fillsJson(widget.circles, widget.polygons),
    );

    final heat = widget.heatmap;
    if (!identical(heat, _heatIn)) {
      _heatIn = heat;
      final heatSpec = MapOverlayStyle.heatLayerJson(heat);
      if (heatSpec != _heatLayerSpec) {
        // A new gradient / radius: swap the layer, in the same place.
        _heatLayerSpec = heatSpec;
        await style.removeStyleLayer(MapOverlayStyle.heatLayer);
        await style.addStyleLayer(
          heatSpec,
          mb.LayerPosition(below: MapOverlayStyle.fillLayer),
        );
      }
      await _push(
        map,
        MapOverlayStyle.heatSource,
        MapOverlayStyle.heatJson(heat),
      );
    }
  }

  // ── Taps and info windows ──────────────────────────────────────────────

  void _onMarkerTap(Object? id) {
    final marker = widget.markers
        .where((m) => m.markerId.value == id)
        .firstOrNull;
    if (marker == null) return;
    if (marker.infoWindow.title != null) {
      _info = marker;
      _placeInfo();
    }
    marker.onTap?.call();
  }

  void _onFillTap(Object? id) {
    if (id is! String) return;
    final colon = id.indexOf(':');
    if (colon < 0) return;
    final value = id.substring(colon + 1);
    if (id.startsWith('circle:')) {
      widget.circles
          .where((c) => c.circleId.value == value)
          .firstOrNull
          ?.onTap
          ?.call();
    } else {
      widget.polygons
          .where((p) => p.polygonId.value == value)
          .firstOrNull
          ?.onTap
          ?.call();
    }
  }

  void _hideInfo() {
    if (_info == null) return;
    if (mounted) {
      setState(() {
        _info = null;
        _infoAt = null;
      });
    }
  }

  Future<void> _placeInfo() async {
    final map = _map;
    final info = _info;
    if (map == null || info == null) return;
    try {
      final px = await map.pixelForCoordinate(
        RidenMapController.point(info.position),
      );
      if (!mounted || _info != info) return;
      final size =
          MapIconPreparer.sizes[info.effectiveIcon.id] ?? const Size(0, 0);
      // The bubble's tip sits on the icon's top edge.
      setState(
        () => _infoAt = Offset(
          px.x + (0.5 - info.anchor.dx) * size.width,
          px.y - info.anchor.dy * size.height,
        ),
      );
    } catch (_) {}
  }

  void _onCameraChanged(mb.CameraChangedEventData e) {
    _controller?.onCameraChanged(e.cameraState);
    widget.onCameraMove?.call(RidenMapController.fromState(e.cameraState));
    if (_info != null) _placeInfo();
  }

  @override
  Widget build(BuildContext context) {
    if (!MapboxConfig.hasToken) return const _MapUnavailable();
    _dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? _dpr;
    final info = _info;
    final at = _infoAt;
    return Stack(
      children: [
        Positioned.fill(
          child: mb.MapWidget(
            key: const ValueKey('riden-mapbox'),
            styleUri: MapboxConfig.styleUri,
            viewport: _viewport,
            onMapCreated: _onMapCreated,
            onStyleLoadedListener: _onStyleLoaded,
            onCameraChangeListener: _onCameraChanged,
          ),
        ),
        if (info != null && at != null)
          Positioned(
            left: at.dx,
            top: at.dy,
            child: FractionalTranslation(
              translation: const Offset(-0.5, -1.0),
              child: _InfoBubble(window: info.infoWindow),
            ),
          ),
      ],
    );
  }
}

class _InfoBubble extends StatelessWidget {
  const _InfoBubble({required this.window});
  final InfoWindow window;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 240),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              window.title ?? '',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.black87,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
            if (window.snippet != null && window.snippet!.isNotEmpty)
              Text(
                window.snippet!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.black54, fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shown instead of a map when the app was built without a Mapbox token.
class _MapUnavailable extends StatelessWidget {
  const _MapUnavailable();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      color: dark ? const Color(0xFF1C1C1E) : const Color(0xFFE9EAEE),
      alignment: Alignment.center,
      child: Text(
        'Map unavailable',
        style: TextStyle(
          color: dark ? Colors.white54 : Colors.black45,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
