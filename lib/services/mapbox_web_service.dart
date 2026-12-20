import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'package:riden_driver_app/map/mapbox_config.dart';

/// One Search Box suggestion. It has no coordinate yet: [MapboxWebService.retrieve]
/// gives one when the driver picks it.
class MapboxSuggestion {
  const MapboxSuggestion({
    required this.mapboxId,
    required this.name,
    required this.address,
  });

  final String mapboxId;
  final String name;
  final String address;
}

/// A place with a coordinate (a retrieved suggestion or a reverse geocode).
class MapboxPlace {
  const MapboxPlace({
    required this.name,
    required this.address,
    required this.lat,
    required this.lng,
    this.title,
  });

  final String name;
  final String address;
  final double lat;
  final double lng;

  /// Reverse geocode only: a short area name (neighbourhood, locality,
  /// street or city — the first the result has).
  final String? title;
}

/// Every Mapbox web-service call the app makes, in one place: Search Box
/// (suggest + retrieve) for place search and Geocoding v6 for reverse
/// geocoding. Road routes are RoadRoutes' (road_routes.dart).
///
/// Request URLs carry the driver's position and the access token, so they
/// are never logged or put in error messages (PIPEDA). Every call fails
/// quietly to an empty / null result.
class MapboxWebService {
  MapboxWebService({http.Client? client, String? accessToken})
    : _client = client ?? http.Client(),
      _token = accessToken ?? MapboxConfig.accessToken;

  final http.Client _client;
  final String _token;

  static const _host = 'api.mapbox.com';
  static const _timeout = Duration(seconds: 10);
  static const _language = 'en';

  /// Riden's markets.
  static const _countries = 'ca,pk';
  static const _searchTypes = 'address,poi,street,neighborhood,locality,place';

  bool get enabled => _token.isNotEmpty;

  void close() => _client.close();

  /// A fresh Search Box session token (a random v4 UUID). One session runs
  /// from the first keystroke to the retrieve of the picked suggestion.
  static String newSessionToken() {
    final r = math.Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<Map?> _getJson(Uri uri) async {
    try {
      final res = await _client.get(uri).timeout(_timeout);
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body);
      return data is Map ? data : null;
    } catch (_) {
      return null; // never surface the URL
    }
  }

  Future<List<MapboxSuggestion>> suggest(
    String query, {
    required String sessionToken,
    double? nearLat,
    double? nearLng,
    int limit = 6,
  }) async {
    if (!enabled) return const [];
    final data = await _getJson(
      Uri.https(_host, '/search/searchbox/v1/suggest', {
        'q': query,
        'session_token': sessionToken,
        'language': _language,
        'country': _countries,
        'types': _searchTypes,
        'limit': '$limit',
        if (nearLat != null && nearLng != null)
          'proximity': '$nearLng,$nearLat',
        'access_token': _token,
      }),
    );
    final list = data?['suggestions'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((s) {
          final id = s['mapbox_id']?.toString() ?? '';
          final name = s['name']?.toString() ?? '';
          final full =
              s['full_address']?.toString() ??
              [
                s['address'],
                s['place_formatted'],
              ].whereType<String>().where((p) => p.isNotEmpty).join(', ');
          return MapboxSuggestion(
            mapboxId: id,
            name: name.isNotEmpty ? name : full,
            address: full.isNotEmpty ? full : name,
          );
        })
        .where((s) => s.mapboxId.isNotEmpty && s.name.isNotEmpty)
        .toList();
  }

  Future<MapboxPlace?> retrieve(
    String mapboxId, {
    required String sessionToken,
  }) async {
    if (!enabled) return null;
    final data = await _getJson(
      Uri.https(
        _host,
        '/search/searchbox/v1/retrieve/${Uri.encodeComponent(mapboxId)}',
        {
          'session_token': sessionToken,
          'language': _language,
          'access_token': _token,
        },
      ),
    );
    final features = data?['features'];
    if (features is! List || features.isEmpty) return null;
    return _place(features.first);
  }

  /// The address at a point, or null.
  Future<MapboxPlace?> reverse(double lat, double lng) async {
    if (!enabled) return null;
    final data = await _getJson(
      Uri.https(_host, '/search/geocode/v6/reverse', {
        'longitude': '$lng',
        'latitude': '$lat',
        'language': _language,
        'limit': '1',
        'access_token': _token,
      }),
    );
    final features = data?['features'];
    if (features is! List || features.isEmpty) return null;
    return _place(features.first);
  }

  static MapboxPlace? _place(Object? f) {
    if (f is! Map) return null;
    final coords = (f['geometry'] as Map?)?['coordinates'];
    if (coords is! List || coords.length < 2) return null;
    final lng = (coords[0] as num?)?.toDouble();
    final lat = (coords[1] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    final p = f['properties'] as Map? ?? const {};
    final name = p['name']?.toString() ?? '';
    final full =
        p['full_address']?.toString() ??
        [
          name,
          p['place_formatted'],
        ].whereType<String>().where((s) => s.isNotEmpty).join(', ');
    String? title;
    final ctx = p['context'];
    if (ctx is Map) {
      for (final key in ['neighborhood', 'locality', 'street', 'place']) {
        final n = (ctx[key] as Map?)?['name']?.toString();
        if (n != null && n.isNotEmpty) {
          title = n;
          break;
        }
      }
    }
    return MapboxPlace(
      name: name.isNotEmpty ? name : full,
      address: full,
      lat: lat,
      lng: lng,
      title: title,
    );
  }
}
