import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mb;

import 'map_types.dart';

/// Camera control for one [RidenMap]. Same calls the app made on Google's
/// controller (animateCamera / moveCamera with a [CameraUpdate]); zooms are
/// converted between Google-scale and Mapbox-scale here (see map_types.dart).
class RidenMapController {
  RidenMapController(this._map);

  final mb.MapboxMap _map;
  bool _disposed = false;
  CameraPosition? _camera;

  /// Mapbox zoom = Google zoom - 1 (512 px vs 256 px world tiles).
  static const double zoomOffset = 1.0;

  static const Duration _defaultAnimation = Duration(milliseconds: 600);

  /// The camera as of the last change the map reported.
  CameraPosition? get cameraPosition => _camera;

  bool get isDisposed => _disposed;

  /// The map widget went away. Further camera calls throw a [StateError]
  /// ("Bad state: …"), which MapCacheService treats as "map gone".
  void dispose() => _disposed = true;

  static mb.Point point(LatLng p) =>
      mb.Point(coordinates: mb.Position(p.longitude, p.latitude));

  static LatLng latLng(mb.Point p) =>
      LatLng(p.coordinates.lat.toDouble(), p.coordinates.lng.toDouble());

  static CameraPosition fromState(mb.CameraState s) => CameraPosition(
    target: latLng(s.center),
    zoom: s.zoom + zoomOffset,
    tilt: s.pitch,
    bearing: s.bearing,
  );

  void onCameraChanged(mb.CameraState s) => _camera = fromState(s);

  void _check() {
    if (_disposed) throw StateError('RidenMapController disposed');
  }

  Future<mb.CameraOptions?> _options(CameraUpdate u) async {
    switch (u.kind) {
      case CameraUpdateKind.position:
        final p = u.position!;
        return mb.CameraOptions(
          center: point(p.target),
          zoom: p.zoom - zoomOffset,
          bearing: p.bearing,
          pitch: p.tilt,
        );
      case CameraUpdateKind.latLng:
        return mb.CameraOptions(center: point(u.target!));
      case CameraUpdateKind.latLngZoom:
        return mb.CameraOptions(
          center: point(u.target!),
          zoom: u.zoom! - zoomOffset,
        );
      case CameraUpdateKind.zoomBy:
        final state = await _map.getCameraState();
        return mb.CameraOptions(zoom: state.zoom + u.zoom!);
      case CameraUpdateKind.bounds:
        final b = u.bounds!;
        final pad = u.padding;
        final fit = await _map.cameraForCoordinateBounds(
          mb.CoordinateBounds(
            southwest: point(b.southwest),
            northeast: point(b.northeast),
            infiniteBounds: false,
          ),
          mb.MbxEdgeInsets(top: pad, left: pad, bottom: pad, right: pad),
          0,
          0,
          // Google stopped a fit at zoom 21; a single point must not dive in.
          21 - zoomOffset,
          null,
        );
        // Flat and north-up, as Google's newLatLngBounds was.
        fit
          ..bearing = 0
          ..pitch = 0;
        return fit;
    }
  }

  /// Animates to [update] over [duration] (600 ms when omitted).
  Future<void> animateCamera(CameraUpdate update, {Duration? duration}) async {
    _check();
    final opts = await _options(update);
    if (opts == null || _disposed) return;
    await _map.easeTo(
      opts,
      mb.MapAnimationOptions(
        duration: (duration ?? _defaultAnimation).inMilliseconds,
      ),
    );
  }

  /// Jumps to [update] without animation.
  Future<void> moveCamera(CameraUpdate update) async {
    _check();
    final opts = await _options(update);
    if (opts == null || _disposed) return;
    await _map.setCamera(opts);
  }

  Future<double> getZoomLevel() async {
    _check();
    return (await _map.getCameraState()).zoom + zoomOffset;
  }
}
