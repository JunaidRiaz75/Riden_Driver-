import 'dart:math';

import 'package:flutter/material.dart';
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/models/demand_zone.dart';

/// Builds the driver-facing **demand heatmap** from the real zone feed,
/// GET /drivers/demand-map (see DemandMapService): every zone with open
/// ride requests becomes a disc of weighted points over its radius, hotter
/// for a higher demand level. Zones with no open requests add nothing, so
/// a quiet market draws an empty layer rather than invented hotspots.
class DemandHeatmapService {
  DemandHeatmapService._();

  /// Classic low→high demand gradient (green → yellow → orange → red).
  static const HeatmapGradient gradient = HeatmapGradient(
    <HeatmapGradientColor>[
      HeatmapGradientColor(Color(0xFF19E617), 0.15),
      HeatmapGradientColor(Color(0xFFB6F514), 0.35),
      HeatmapGradientColor(Color(0xFFFFD400), 0.55),
      HeatmapGradientColor(Color(0xFFFF7A00), 0.75),
      HeatmapGradientColor(Color(0xFFFF2419), 1.0),
    ],
  );

  /// Heat per demand level (the API's LOW … VERY_HIGH).
  static double levelWeight(String demandLevel) {
    switch (demandLevel) {
      case 'VERY_HIGH':
        return 4;
      case 'HIGH':
        return 3;
      case 'MEDIUM':
        return 2;
      default:
        return 1;
    }
  }

  // Ring layout of each zone's disc: the centre plus points at these
  // fractions of the radius, [_ringPoints] per ring. Fixed, so the same
  // feed always draws the same picture.
  static const List<double> _rings = [0.33, 0.66, 0.95];
  static const int _ringPoints = 8;

  /// Weighted points for [zones]. The core of each zone carries the full
  /// level weight and the edge fades to about a third of it.
  static List<WeightedLatLng> pointsFromZones(List<DemandZone> zones) {
    final points = <WeightedLatLng>[];
    for (final z in zones) {
      if (z.openRequests <= 0) continue;
      if (z.centreLat == 0 && z.centreLng == 0) continue;
      final centre = LatLng(z.centreLat, z.centreLng);
      final w = levelWeight(z.demandLevel);
      final radiusKm = max(z.radiusM, 100) / 1000.0;
      points.add(WeightedLatLng(centre, weight: w));
      for (var r = 0; r < _rings.length; r++) {
        final frac = _rings[r];
        // Stagger alternate rings so the disc fills evenly.
        final phase = r.isOdd ? pi / _ringPoints : 0.0;
        for (var i = 0; i < _ringPoints; i++) {
          final bearing = phase + 2 * pi * i / _ringPoints;
          points.add(WeightedLatLng(
            _offset(centre, radiusKm * frac, bearing),
            weight: w * (1 - 0.7 * frac),
          ));
        }
      }
    }
    return points;
  }

  /// Moves [origin] by [distanceKm] along [bearingRad] (equirectangular approx).
  static LatLng _offset(LatLng origin, double distanceKm, double bearingRad) {
    const earthKm = 6371.0;
    final dLat = (distanceKm / earthKm) * cos(bearingRad);
    final dLng = (distanceKm / earthKm) *
        sin(bearingRad) /
        cos(origin.latitude * pi / 180);
    return LatLng(
      origin.latitude + dLat * 180 / pi,
      origin.longitude + dLng * 180 / pi,
    );
  }
}
