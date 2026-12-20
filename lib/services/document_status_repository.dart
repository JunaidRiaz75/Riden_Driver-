import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// Where the driver's documents-with-expiry come from.
abstract class DocumentStatusRepository {
  /// Every document that has an expiry date, or null when the driver's own
  /// checklist could not be read (so the caller keeps what it had).
  Future<List<DriverDocumentStatus>?> fetch({required DateTime now});
}

typedef DocumentGet = Future<http.Response> Function(Uri url);

Future<http.Response> _authedSend(Uri url) => authedGet(url);

/// The brief names `GET /drivers/me/documents/status`; the API has no such
/// route. The expiry dates are on the checklists the Documents sheet already
/// reads, so this reads those:
///
///  * `GET /drivers/documents/checklist` - the driver's own documents;
///  * `GET /driver/vehicle/all`, then `GET /driver/vehicle/{id}/documents/
///    checklist` for each car - insurance, registration, ...
///
/// A vehicle that can't be read is skipped; only a failure of the driver's
/// own checklist fails the whole read.
class HttpDocumentStatusRepository implements DocumentStatusRepository {
  HttpDocumentStatusRepository({DocumentGet? get, this.maxVehicles = 8})
    : _get = get ?? _authedSend;

  final DocumentGet _get;

  /// A guard against an account with a long garage.
  final int maxVehicles;

  @override
  Future<List<DriverDocumentStatus>?> fetch({required DateTime now}) async {
    final out = <DriverDocumentStatus>[];
    try {
      final res = await _get(Uri.parse(ApiConstants.driverDocumentsChecklistEndpoint));
      if (res.statusCode != 200) return null;
      out.addAll(_rows(jsonDecode(res.body), now: now));
    } catch (_) {
      return null;
    }

    try {
      final res = await _get(Uri.parse(ApiConstants.myVehiclesAllEndpoint));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        final vehicles = body is Map && body['items'] is List
            ? (body['items'] as List).whereType<Map>().take(maxVehicles)
            : const <Map>[];
        for (final v in vehicles) {
          final id = v['id']?.toString() ?? '';
          if (id.isEmpty) continue;
          try {
            final ck = await _get(
              Uri.parse(ApiConstants.vehicleDocumentsChecklistEndpoint(id)),
            );
            if (ck.statusCode == 200) {
              out.addAll(_rows(jsonDecode(ck.body), now: now, vehicleId: id));
            }
          } catch (_) {
            // this car's paperwork stays unknown; the others still count
          }
        }
      }
    } catch (_) {
      // no garage readable: the driver's own documents still count
    }
    return out;
  }

  static Iterable<DriverDocumentStatus> _rows(
    Object? body, {
    required DateTime now,
    String? vehicleId,
  }) sync* {
    if (body is! Map || body['documents'] is! List) return;
    for (final raw in body['documents'] as List) {
      final parsed = DriverDocumentStatus.tryParse(
        raw,
        now: now,
        vehicleId: vehicleId,
      );
      if (parsed != null) yield parsed;
    }
  }
}
