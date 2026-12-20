import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:riden_driver_app/services/mapbox_web_service.dart';

/// One place-search result. Mapbox Search Box suggestions carry no
/// coordinates, so a suggestion carries its [placeId] (the Mapbox
/// `mapbox_id`) and [PlaceSearchService.resolve] turns it into a point only
/// when the driver picks it (one retrieve call per pick, not one per
/// keystroke).
class PlaceResult {
  const PlaceResult({
    required this.name,
    required this.address,
    this.lat,
    this.lng,
    this.placeId,
  });

  final String name;
  final String address;
  final double? lat;
  final double? lng;
  final String? placeId;

  bool get hasPoint => lat != null && lng != null;
}

/// Address / place search for the demand map: Mapbox Search Box (suggest +
/// retrieve, see [MapboxWebService]), and OpenStreetMap Nominatim only when
/// Mapbox gives nothing (no token, quota, offline).
class PlaceSearchService {
  PlaceSearchService({http.Client? client, String? mapboxToken})
    : _client = client ?? http.Client() {
    _mapbox = MapboxWebService(client: _client, accessToken: mapboxToken);
  }

  final http.Client _client;
  late final MapboxWebService _mapbox;

  /// One Search Box session per search: from the first keystroke to the
  /// retrieve of the picked result.
  String _session = MapboxWebService.newSessionToken();

  /// Releases the HTTP client (the screen that owns this calls it).
  void close() => _client.close();

  static const _lang = 'en';
  static const _timeout = Duration(seconds: 10);

  /// Minimum query length before anything is sent.
  static const int minQuery = 3;

  Future<List<PlaceResult>> search(
    String query, {
    double? nearLat,
    double? nearLng,
  }) async {
    final q = query.trim();
    if (q.length < minQuery) return const [];
    final suggestions = await _mapbox.suggest(
      q,
      sessionToken: _session,
      nearLat: nearLat,
      nearLng: nearLng,
    );
    if (suggestions.isNotEmpty) {
      return [
        for (final s in suggestions)
          PlaceResult(name: s.name, address: s.address, placeId: s.mapboxId),
      ];
    }
    return _nominatim(q, nearLat: nearLat, nearLng: nearLng);
  }

  Future<List<PlaceResult>> _nominatim(
    String q, {
    double? nearLat,
    double? nearLng,
  }) async {
    // A ~50 km box around the driver biases results to their city.
    final box = nearLat != null && nearLng != null
        ? '&viewbox=${nearLng - 0.6},${nearLat + 0.45},${nearLng + 0.6},${nearLat - 0.45}'
        : '';
    final uri = Uri.parse(
      'https://nominatim.openstreetmap.org/search'
      '?q=${Uri.encodeQueryComponent(q)}'
      '&format=jsonv2&limit=6&accept-language=$_lang$box',
    );
    try {
      final res = await _client
          .get(uri, headers: const {'User-Agent': 'riden-driver-app/1.0'})
          .timeout(_timeout);
      if (res.statusCode != 200) return const [];
      final list = jsonDecode(res.body);
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map((e) {
            final full = (e['display_name']?.toString() ?? '').trim();
            return PlaceResult(
              name: full.split(',').first.trim(),
              address: full,
              lat: double.tryParse(e['lat']?.toString() ?? ''),
              lng: double.tryParse(e['lon']?.toString() ?? ''),
            );
          })
          .where((p) => p.hasPoint)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// The picked result with a coordinate, or null when it can't be resolved.
  Future<PlaceResult?> resolve(PlaceResult place) async {
    if (place.hasPoint) return place;
    final id = place.placeId;
    if (id == null || id.isEmpty) return null;
    final found = await _mapbox.retrieve(id, sessionToken: _session);
    // A retrieve ends the Search Box session; the next search starts anew.
    _session = MapboxWebService.newSessionToken();
    if (found == null) return null;
    return PlaceResult(
      name: place.name,
      address: found.address.isNotEmpty ? found.address : place.address,
      lat: found.lat,
      lng: found.lng,
    );
  }
}
