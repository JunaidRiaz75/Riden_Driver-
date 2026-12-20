import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/demand_zone.dart';

/// GET /drivers/demand-map?lat&lng — the driver's zone-by-zone demand
/// picture (open requests, competing drivers, surge, demand level).
class DemandMapService {
  DemandMapService._();

  static String get _endpoint =>
      '${ApiConstants.baseUrl.replaceAll('/auth', '')}/drivers/demand-map';

  static Future<DemandMapResult> fetch(
    String token, {
    required double lat,
    required double lng,
  }) async {
    if (token.isEmpty) return DemandMapResult.empty;
    final uri = Uri.parse(_endpoint).replace(queryParameters: {
      'lat': lat.toStringAsFixed(6),
      'lng': lng.toStringAsFixed(6),
    });
    final res = await http.get(uri, headers: {
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    }).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('demand-map ${res.statusCode}: ${res.body}');
    }
    final data = json.decode(res.body);
    if (data is! Map<String, dynamic>) return DemandMapResult.empty;
    return DemandMapResult.fromJson(data);
  }
}
