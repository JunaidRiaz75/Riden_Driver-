import 'dart:convert';

import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Menu/Document/document_checklist.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// Finds the specific document a driver still needs to act on (rejected, or
/// an admin's re-upload request) — the same per-document truth the
/// Documents sheet lists (`GET` the driver's checklist, then each vehicle's),
/// not the generic aggregate line the activation-status endpoint's
/// `documents` step sends (e.g. "0 of 3 approved, 2 in review, 1 needs a
/// new upload"). Used by the activation banner and the Approval status screen
/// to identify documents that need a replacement upload.
class MissingDocumentFinder {
  const MissingDocumentFinder._();

  static bool needsAction(Map<String, dynamic> doc) =>
      doc['exempt'] != true &&
      (doc['status'] == 'rejected' || doc['status'] == 'requested');

  /// The first flagged document's label, or null if none could be read right
  /// now (offline, the server is down, or nothing is actually flagged).
  static Future<String?> find() async {
    final documents = await actionableDocuments();
    if (documents == null) return null;
    for (final doc in documents) {
      final label = doc['label']?.toString().trim();
      if (label != null && label.isNotEmpty) return label;
    }
    return null;
  }

  /// Current driver and vehicle documents the admin asked to be uploaded
  /// again. Null means the driver's checklist could not be loaded.
  static Future<List<Map<String, dynamic>>?> actionableDocuments() async {
    var driverChecklistLoaded = false;
    var vehicleListLoaded = false;
    var driverRows = <Map<String, dynamic>>[];
    try {
      final res = await authedGet(
        Uri.parse(ApiConstants.driverDocumentsChecklistEndpoint),
      );
      if (res.statusCode == 200) {
        final checklist = DriverDocumentChecklist.parse(json.decode(res.body));
        if (checklist != null) {
          driverRows = checklist.documents;
          driverChecklistLoaded = true;
          try {
            final reqRes = await authedGet(
              Uri.parse(ApiConstants.driverDocumentRequestsEndpoint),
            );
            if (reqRes.statusCode == 200) {
              driverRows = DriverDocumentChecklist.withRequests(
                driverRows,
                json.decode(reqRes.body),
              );
            }
          } catch (_) {}
        }
      }
    } catch (_) {}

    final documents = [...driverRows];
    try {
      final res = await authedGet(
        Uri.parse(ApiConstants.myVehiclesAllEndpoint),
      );
      if (res.statusCode == 200) {
        vehicleListLoaded = true;
        final data = json.decode(res.body) as Map<String, dynamic>;
        final vehicles = ((data['items'] as List?) ?? []).whereType<Map>();
        for (final v in vehicles) {
          final vid = v['id']?.toString() ?? '';
          if (vid.isEmpty) continue;
          try {
            final ck = await authedGet(
              Uri.parse(ApiConstants.vehicleDocumentsChecklistEndpoint(vid)),
            );
            if (ck.statusCode != 200) continue;
            documents.addAll(
              DriverDocumentChecklist.vehicleRows(
                json.decode(ck.body),
              ).map((doc) => {...doc, '_vehicle_id': vid}),
            );
          } catch (_) {}
        }
      }
    } catch (_) {}
    if (!driverChecklistLoaded && !vehicleListLoaded) return null;
    return documents.where(needsAction).toList(growable: false);
  }
}
