import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';

/// One active Thrust (surge) zone in the driver's city — a circular
/// geofence with the earnings multiplier currently applied inside it.
class ThrustZone {
  const ThrustZone({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.radiusMeters,
    required this.multiplier,
  });

  final String id;
  final String name;
  final double lat;
  final double lng;
  final double radiusMeters;
  final double multiplier;

  /// Intensity tier (matches the map glyph's bolt count):
  /// 1 ≤1.25× · 2 <1.5× · 3 ≤2× · 4 >2×.
  int get tier {
    if (multiplier <= 1.25) return 1;
    if (multiplier < 1.5) return 2;
    if (multiplier <= 2.0) return 3;
    return 4;
  }

  factory ThrustZone.fromJson(Map<String, dynamic> j) => ThrustZone(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? 'Thrust zone').toString(),
        lat: (j['center_lat'] as num?)?.toDouble() ?? 0,
        lng: (j['center_lng'] as num?)?.toDouble() ?? 0,
        radiusMeters: (j['radius_meters'] as num?)?.toDouble() ?? 1500,
        multiplier: (j['multiplier'] as num?)?.toDouble() ?? 1,
      );
}

/// Market-wide Thrust — most surge runs city-wide, not as a drawn zone.
class MarketThrust {
  const MarketThrust({
    required this.multiplier,
    required this.reason,
    required this.boundary,
    this.centerLat,
    this.centerLng,
  });

  final double multiplier;
  final String reason;
  final List<List<double>> boundary; // [lng, lat] pairs (GeoJSON order)
  final double? centerLat;
  final double? centerLng;

  factory MarketThrust.fromJson(Map<String, dynamic> j) => MarketThrust(
        multiplier: (j['multiplier'] as num?)?.toDouble() ?? 1,
        reason: (j['reason'] ?? '').toString(),
        boundary: ((j['boundary'] as List?) ?? const [])
            .whereType<List>()
            .map((p) => p.map((v) => (v as num).toDouble()).toList())
            .toList(),
        centerLat: (j['center_lat'] as num?)?.toDouble(),
        centerLng: (j['center_lng'] as num?)?.toDouble(),
      );
}

class ThrustFeed {
  const ThrustFeed({required this.zones, this.marketThrust});
  final List<ThrustZone> zones;
  final MarketThrust? marketThrust;
  static const empty = ThrustFeed(zones: []);
}

/// Fetches the driver's live Thrust picture (GET /drivers/thrust-zones):
/// active surge zones plus the market-wide multiplier. Short cache so
/// operator changes (on/off, pin) reach the map within ~20 s, matching
/// the ops console's refresh behaviour.
class ThrustZoneService {
  ThrustZoneService._();

  static ThrustFeed _cached = ThrustFeed.empty;
  static DateTime? _fetchedAt;
  static const _ttl = Duration(seconds: 10);

  static String get _endpoint =>
      '${ApiConstants.baseUrl.replaceAll('/auth', '')}/drivers/thrust-zones';

  static Future<ThrustFeed> fetch(String token) async {
    if (token.isEmpty) return ThrustFeed.empty;
    final at = _fetchedAt;
    if (at != null && DateTime.now().difference(at) < _ttl) return _cached;
    try {
      final res = await http.get(
        Uri.parse(_endpoint),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return _cached;
      final body = jsonDecode(res.body);
      List zonesRaw;
      MarketThrust? market;
      if (body is Map<String, dynamic>) {
        zonesRaw = (body['zones'] as List?) ?? const [];
        final mt = body['market_thrust'];
        if (mt is Map<String, dynamic>) market = MarketThrust.fromJson(mt);
      } else if (body is List) {
        zonesRaw = body; // legacy shape
      } else {
        return _cached;
      }
      _cached = ThrustFeed(
        zones: zonesRaw
            .whereType<Map<String, dynamic>>()
            .map(ThrustZone.fromJson)
            .where((z) => z.lat != 0 || z.lng != 0)
            .toList(),
        marketThrust: market,
      );
      _fetchedAt = DateTime.now();
      return _cached;
    } catch (_) {
      return _cached;
    }
  }
}
