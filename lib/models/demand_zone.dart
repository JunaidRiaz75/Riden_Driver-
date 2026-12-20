import 'package:flutter/material.dart';

/// One demand zone from GET /drivers/demand-map.
class DemandZone {
  const DemandZone({
    required this.zoneId,
    required this.zoneName,
    required this.centreLat,
    required this.centreLng,
    required this.radiusM,
    required this.demandLevel,
    required this.surgeMultiplier,
    required this.openRequests,
    required this.activeDrivers,
    required this.colourHex,
    this.distanceKm,
  });

  final String zoneId;
  final String zoneName;
  final double centreLat;
  final double centreLng;
  final int radiusM;
  final String demandLevel; // LOW | MEDIUM | HIGH | VERY_HIGH
  final double surgeMultiplier;
  final int openRequests;
  final int activeDrivers;
  final String colourHex;
  final double? distanceKm;

  factory DemandZone.fromJson(Map<String, dynamic> j) => DemandZone(
        zoneId: (j['zone_id'] ?? j['zone_name'] ?? '').toString(),
        zoneName: (j['zone_name'] ?? 'Zone').toString(),
        centreLat: (j['centre_lat'] as num?)?.toDouble() ?? 0,
        centreLng: (j['centre_lng'] as num?)?.toDouble() ?? 0,
        radiusM: (j['radius_m'] as num?)?.toInt() ?? 800,
        demandLevel: (j['demand_level'] ?? 'LOW').toString(),
        surgeMultiplier: (j['surge_multiplier'] as num?)?.toDouble() ?? 1.0,
        openRequests: (j['open_requests'] as num?)?.toInt() ?? 0,
        activeDrivers: (j['active_drivers'] as num?)?.toInt() ?? 0,
        colourHex: (j['colour_hex'] ?? '#22C55E').toString(),
        distanceKm: (j['distance_km'] as num?)?.toDouble(),
      );

  Color get colour {
    final raw = colourHex.replaceAll('#', '');
    final v = int.tryParse(raw.length == 6 ? 'FF$raw' : raw, radix: 16);
    return v == null ? const Color(0xFF22C55E) : Color(v);
  }

  /// Fill opacity per level (LOW .25 · MEDIUM .35 · HIGH .45 · VERY_HIGH .55).
  double get fillOpacity {
    switch (demandLevel) {
      case 'VERY_HIGH':
        return 0.55;
      case 'HIGH':
        return 0.45;
      case 'MEDIUM':
        return 0.35;
      default:
        return 0.25;
    }
  }

  String get levelLabel => demandLevel.replaceAll('_', ' ');

  // Brand word is "Thrust" everywhere riders/drivers see it.
  String get surgeLabel => '${formatMultiplier(surgeMultiplier)}× Thrust';

  /// A Thrust multiplier as the server sent it (it rounds to 2 dp), up to two
  /// decimals without trailing zeros: 1.25 → "1.25", 1.5 → "1.5", 2.0 → "2".
  /// One decimal rounded 1.25 up to "1.3", overstating the multiplier.
  static String formatMultiplier(double m) {
    var s = m.toStringAsFixed(2);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '');
      if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    }
    return s;
  }

  /// Universal Google Maps directions link (driving); opens the Maps app
  /// where installed, the browser otherwise.
  Uri get navigationUri => Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$centreLat,$centreLng&travelmode=driving');
}

class DemandMapResult {
  const DemandMapResult({
    required this.zones,
    required this.driverLat,
    required this.driverLng,
    required this.updatedAt,
  });

  final List<DemandZone> zones;
  final double? driverLat;
  final double? driverLng;
  final DateTime? updatedAt;

  static const empty = DemandMapResult(zones: [], driverLat: null, driverLng: null, updatedAt: null);

  factory DemandMapResult.fromJson(Map<String, dynamic> j) => DemandMapResult(
        zones: ((j['zones'] as List?) ?? const [])
            .whereType<Map>()
            .map((z) => DemandZone.fromJson(Map<String, dynamic>.from(z)))
            .toList(),
        driverLat: (j['driver_lat'] as num?)?.toDouble(),
        driverLng: (j['driver_lng'] as num?)?.toDouble(),
        updatedAt: DateTime.tryParse(j['updated_at']?.toString() ?? '') ?? DateTime.now(),
      );
}
