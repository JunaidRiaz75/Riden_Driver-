import 'dart:typed_data';
import 'dart:ui' show Color, Offset, VoidCallback;

import 'package:flutter/painting.dart' show ImageConfiguration;
import 'package:flutter/services.dart' show rootBundle;

/// The map overlay types the app's screens and services work with.
///
/// Plain Dart, no map SDK: the app used to hand google_maps_flutter types
/// around everywhere, so these keep the same names and shapes (LatLng,
/// Marker, Polyline, CameraPosition …) and only [RidenMap] knows that the
/// engine underneath is Mapbox. Services and tests can use them without a
/// platform view.
///
/// Zoom levels here are Google-scale (256 px world tiles), as all the app's
/// tuned camera constants are. Mapbox uses 512 px tiles, so [RidenMap]
/// subtracts one zoom level on the way in and adds it back on the way out —
/// the same zoom number shows the same area as before the switch.

/// A latitude/longitude pair in degrees.
class LatLng {
  const LatLng(double latitude, double longitude)
    : latitude = latitude < -90.0 ? -90.0 : (90.0 < latitude ? 90.0 : latitude),
      // Same normalisation Google applied: longitude wraps into [-180, 180).
      longitude = longitude >= -180 && longitude < 180
          ? longitude
          : (longitude + 180.0) % 360.0 - 180.0;

  final double latitude;
  final double longitude;

  @override
  bool operator ==(Object other) =>
      other is LatLng &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(latitude, longitude);

  @override
  String toString() => 'LatLng($latitude, $longitude)';
}

/// A lat/lng rectangle.
class LatLngBounds {
  const LatLngBounds({required this.southwest, required this.northeast});

  final LatLng southwest;
  final LatLng northeast;

  bool contains(LatLng p) =>
      p.latitude >= southwest.latitude &&
      p.latitude <= northeast.latitude &&
      p.longitude >= southwest.longitude &&
      p.longitude <= northeast.longitude;

  @override
  bool operator ==(Object other) =>
      other is LatLngBounds &&
      other.southwest == southwest &&
      other.northeast == northeast;

  @override
  int get hashCode => Object.hash(southwest, northeast);
}

/// Where the camera looks. [zoom] is Google-scale (see the file comment),
/// [tilt] is the pitch in degrees, [bearing] degrees clockwise from north.
class CameraPosition {
  const CameraPosition({
    required this.target,
    this.zoom = 0,
    this.tilt = 0,
    this.bearing = 0,
  });

  final LatLng target;
  final double zoom;
  final double tilt;
  final double bearing;

  @override
  bool operator ==(Object other) =>
      other is CameraPosition &&
      other.target == target &&
      other.zoom == zoom &&
      other.tilt == tilt &&
      other.bearing == bearing;

  @override
  int get hashCode => Object.hash(target, zoom, tilt, bearing);

  @override
  String toString() =>
      'CameraPosition(target: $target, zoom: $zoom, tilt: $tilt, bearing: $bearing)';
}

enum CameraUpdateKind { position, latLng, latLngZoom, bounds, zoomBy }

/// A camera move for [RidenMapController.animateCamera].
class CameraUpdate {
  const CameraUpdate._(
    this.kind, {
    this.position,
    this.target,
    this.zoom,
    this.bounds,
    this.padding = 0,
  });

  final CameraUpdateKind kind;
  final CameraPosition? position;
  final LatLng? target;
  final double? zoom;
  final LatLngBounds? bounds;
  final double padding;

  static CameraUpdate newCameraPosition(CameraPosition p) =>
      CameraUpdate._(CameraUpdateKind.position, position: p);

  /// Moves the centre only; zoom, tilt and bearing stay.
  static CameraUpdate newLatLng(LatLng target) =>
      CameraUpdate._(CameraUpdateKind.latLng, target: target);

  /// Moves the centre and sets the zoom; tilt and bearing stay.
  static CameraUpdate newLatLngZoom(LatLng target, double zoom) =>
      CameraUpdate._(CameraUpdateKind.latLngZoom, target: target, zoom: zoom);

  /// Frames [bounds] flat and north-up with [padding] logical px all round.
  static CameraUpdate newLatLngBounds(LatLngBounds bounds, double padding) =>
      CameraUpdate._(CameraUpdateKind.bounds, bounds: bounds, padding: padding);

  static CameraUpdate zoomBy(double amount) =>
      CameraUpdate._(CameraUpdateKind.zoomBy, zoom: amount);
}

/// A marker image. PNG bytes drawn at [width] x [height] logical px (when
/// only one is given the other keeps the aspect ratio; with neither, the
/// image is shown at its pixel size divided by [imagePixelRatio], or by the
/// device pixel ratio when that is null too).
///
/// [MapIcon.defaultMarkerWithHue] is a plain coloured teardrop pin, the
/// stand-in Google used to draw while a custom icon was still loading.
class MapIcon {
  MapIcon.bytes(
    Uint8List this.bytes, {
    this.width,
    this.height,
    this.imagePixelRatio,
  }) : hue = null,
       id = 'riden-icon-${_nextId++}';

  MapIcon._pin(double this.hue)
    : bytes = null,
      width = 27,
      height = 43,
      imagePixelRatio = null,
      id = 'riden-pin-${hue.round()}';

  static int _nextId = 0;

  /// Unique per icon; the renderer registers each id with the map once.
  final String id;
  final Uint8List? bytes;
  final double? width;
  final double? height;
  final double? imagePixelRatio;

  /// Set for a default pin (degrees on the colour wheel).
  final double? hue;

  static const double hueRed = 0.0;
  static const double hueOrange = 30.0;
  static const double hueYellow = 60.0;
  static const double hueGreen = 120.0;
  static const double hueCyan = 180.0;
  static const double hueAzure = 210.0;
  static const double hueBlue = 240.0;
  static const double hueViolet = 270.0;
  static const double hueMagenta = 300.0;
  static const double hueRose = 330.0;

  static final MapIcon defaultMarker = MapIcon._pin(hueRed);

  static final Map<double, MapIcon> _pins = {};
  static MapIcon defaultMarkerWithHue(double hue) =>
      _pins[hue] ??= MapIcon._pin(hue);

  /// An image from the app's assets, shown at [width] x [height] logical px.
  static Future<MapIcon> asset(
    ImageConfiguration configuration,
    String assetName, {
    double? width,
    double? height,
    double? imagePixelRatio,
  }) async {
    final data = await rootBundle.load(assetName);
    return MapIcon.bytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      width: width,
      height: height,
      imagePixelRatio: imagePixelRatio,
    );
  }
}

/// Text shown in a small bubble above a marker when it is tapped.
class InfoWindow {
  const InfoWindow({this.title, this.snippet});

  final String? title;
  final String? snippet;

  static const InfoWindow noText = InfoWindow();
}

class MarkerId {
  const MarkerId(this.value);
  final String value;

  @override
  bool operator ==(Object other) => other is MarkerId && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

/// A point marker.
///
/// [rotation] is degrees clockwise. By default it is measured from "up the
/// screen" (the icon ignores the map's bearing). With [rotateWithMap] it is
/// a compass heading instead — measured from north, the map turns the icon
/// with it — while the icon still faces the screen in a tilted view. The
/// driver's own nav badge uses that.
class Marker {
  const Marker({
    required this.markerId,
    this.position = const LatLng(0, 0),
    this.icon,
    this.anchor = const Offset(0.5, 1.0),
    this.rotation = 0,
    this.rotateWithMap = false,
    this.flat = false,
    this.zIndexInt = 0,
    this.infoWindow = InfoWindow.noText,
    this.onTap,
    this.consumeTapEvents = false,
    this.visible = true,
    this.alpha = 1.0,
  });

  final MarkerId markerId;
  final LatLng position;

  /// Null is the default red pin.
  final MapIcon? icon;
  final Offset anchor;
  final double rotation;
  final bool rotateWithMap;

  /// Lies on the map (tilts with it) and rotates with it.
  final bool flat;
  final int zIndexInt;
  final InfoWindow infoWindow;
  final VoidCallback? onTap;
  final bool consumeTapEvents;
  final bool visible;
  final double alpha;

  MapIcon get effectiveIcon => icon ?? MapIcon.defaultMarker;

  // Identity is the id, as Google's markers were — a Set<Marker> holds one
  // marker per id.
  @override
  bool operator ==(Object other) =>
      other is Marker && other.markerId == markerId;

  @override
  int get hashCode => markerId.hashCode;
}

class PolylineId {
  const PolylineId(this.value);
  final String value;

  @override
  bool operator ==(Object other) => other is PolylineId && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

enum _CapKind { butt, round, square }

class Cap {
  const Cap._(this._kind);
  final _CapKind _kind;

  static const Cap buttCap = Cap._(_CapKind.butt);
  static const Cap roundCap = Cap._(_CapKind.round);
  static const Cap squareCap = Cap._(_CapKind.square);

  bool get isRound => _kind == _CapKind.round;
}

enum JointType { mitered, bevel, round }

/// One piece of a dash pattern, in logical px.
class PatternItem {
  const PatternItem._(this.isDash, this.length);
  final bool isDash;
  final double length;

  static PatternItem dash(double length) => PatternItem._(true, length);
  static PatternItem gap(double length) => PatternItem._(false, length);
}

class Polyline {
  const Polyline({
    required this.polylineId,
    this.points = const <LatLng>[],
    this.color = const Color(0xFF000000),
    this.width = 10,
    this.patterns = const <PatternItem>[],
    this.startCap = Cap.buttCap,
    this.endCap = Cap.buttCap,
    this.jointType = JointType.mitered,
    this.zIndex = 0,
    this.visible = true,
    this.geodesic = false,
    this.consumeTapEvents = false,
    this.onTap,
    this.zoomWidths,
  });

  final PolylineId polylineId;
  final List<LatLng> points;
  final Color color;

  /// Logical px.
  final int width;

  /// Set: the line thickens as the map zooms in — these widths at zoom 12
  /// and zoom 18, [width] at zoom 16, interpolated between. Null: [width]
  /// at every zoom.
  final ({double z12, double z18})? zoomWidths;
  final List<PatternItem> patterns;
  final Cap startCap;
  final Cap endCap;
  final JointType jointType;
  final int zIndex;
  final bool visible;
  final bool geodesic;
  final bool consumeTapEvents;
  final VoidCallback? onTap;

  @override
  bool operator ==(Object other) =>
      other is Polyline && other.polylineId == polylineId;

  @override
  int get hashCode => polylineId.hashCode;
}

class CircleId {
  const CircleId(this.value);
  final String value;

  @override
  bool operator ==(Object other) => other is CircleId && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

/// A circle on the ground, [radius] in metres.
class Circle {
  const Circle({
    required this.circleId,
    this.center = const LatLng(0, 0),
    this.radius = 0,
    this.fillColor = const Color(0x00000000),
    this.strokeColor = const Color(0xFF000000),
    this.strokeWidth = 10,
    this.zIndex = 0,
    this.visible = true,
    this.consumeTapEvents = false,
    this.onTap,
  });

  final CircleId circleId;
  final LatLng center;
  final double radius;
  final Color fillColor;
  final Color strokeColor;
  final int strokeWidth;
  final int zIndex;
  final bool visible;
  final bool consumeTapEvents;
  final VoidCallback? onTap;

  @override
  bool operator ==(Object other) =>
      other is Circle && other.circleId == circleId;

  @override
  int get hashCode => circleId.hashCode;
}

class PolygonId {
  const PolygonId(this.value);
  final String value;

  @override
  bool operator ==(Object other) => other is PolygonId && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

class Polygon {
  const Polygon({
    required this.polygonId,
    this.points = const <LatLng>[],
    this.fillColor = const Color(0xFF000000),
    this.strokeColor = const Color(0xFF000000),
    this.strokeWidth = 10,
    this.zIndex = 0,
    this.visible = true,
    this.consumeTapEvents = false,
    this.onTap,
  });

  final PolygonId polygonId;
  final List<LatLng> points;
  final Color fillColor;
  final Color strokeColor;
  final int strokeWidth;
  final int zIndex;
  final bool visible;
  final bool consumeTapEvents;
  final VoidCallback? onTap;

  @override
  bool operator ==(Object other) =>
      other is Polygon && other.polygonId == polygonId;

  @override
  int get hashCode => polygonId.hashCode;
}

/// One heatmap sample.
class WeightedLatLng {
  const WeightedLatLng(this.point, {this.weight = 1.0});
  final LatLng point;
  final double weight;
}

class HeatmapGradientColor {
  const HeatmapGradientColor(this.color, this.startPoint);
  final Color color;

  /// 0..1 share of the maximum density where this colour starts.
  final double startPoint;
}

class HeatmapGradient {
  const HeatmapGradient(this.colors);
  final List<HeatmapGradientColor> colors;
}

/// A heatmap layer: [points] blended with [gradient], each point spreading
/// [radiusPx] logical px.
class Heatmap {
  const Heatmap({
    required this.data,
    required this.gradient,
    this.radiusPx = 50,
    this.opacity = 0.7,
  });

  final List<WeightedLatLng> data;
  final HeatmapGradient gradient;
  final double radiusPx;
  final double opacity;
}
