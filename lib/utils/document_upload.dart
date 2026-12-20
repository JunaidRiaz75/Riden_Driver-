import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:riden_driver_app/models/document_pages.dart';

/// The multipart requests for the driver's document photos, built in one
/// place so the check and the upload send the same bytes the same way (the
/// `qc_token` from the check is bound to the file's SHA-256).

/// The page's real type from its bytes: PDF, PNG or JPEG. Anything else is
/// still declared JPEG, as before, and the server answers for it.
MediaType documentContentType(Uint8List bytes) => documentPageType(bytes);

String _filename(String base, MediaType type) => '$base.${switch (type.subtype) {
  'png' => 'png',
  'pdf' => 'pdf',
  _ => 'jpg',
}}';

/// Page 1 goes as `file` (as before); pages 2..N as repeated `pages`; one
/// `page_labels` per page (page 1 included) only when [pageLabels] is set.
/// An older API ignores the extra fields and keeps page 1.
void _addPages(
  http.MultipartRequest request, {
  required String documentType,
  required Uint8List bytes,
  required List<Uint8List> extraPages,
  List<String>? pageLabels,
}) {
  final type = documentContentType(bytes);
  request.files.add(http.MultipartFile.fromBytes(
    'file',
    bytes,
    filename: _filename(documentType, type),
    contentType: type,
  ));
  for (var i = 0; i < extraPages.length; i++) {
    final page = extraPages[i];
    final pageType = documentContentType(page);
    request.files.add(http.MultipartFile.fromBytes(
      'pages',
      page,
      filename: _filename('${documentType}_p${i + 2}', pageType),
      contentType: pageType,
    ));
  }
  if (pageLabels != null && pageLabels.isNotEmpty) {
    // http's `fields` is a map (one value per name), so the repeated form
    // field goes as filename-less parts — the server reads those as fields.
    for (final label in pageLabels) {
      request.files.add(http.MultipartFile.fromString('page_labels', label));
    }
  }
}

/// The document's `expiry_date` (`YYYY-MM-DD`, the whole document, not a
/// page) when the driver entered one. An older API ignores it.
void _addExpiry(http.MultipartRequest request, String? expiryDate) {
  if (expiryDate != null && expiryDate.isNotEmpty) {
    request.fields['expiry_date'] = expiryDate;
  }
}

/// `POST /drivers/documents` — `driver_id`, `document_type`, page 1 as
/// `file`, the optional `qc_token` from the instant check of page 1's bytes,
/// plus [extraPages] / [pageLabels] for a multi-page document.
http.MultipartRequest driverDocumentUploadRequest({
  required Uri url,
  required String accessToken,
  required String driverId,
  required String documentType,
  required Uint8List bytes,
  String? qcToken,
  List<Uint8List> extraPages = const [],
  List<String>? pageLabels,
  String? expiryDate,
}) {
  final request = http.MultipartRequest('POST', url);
  request.headers.addAll({
    'Authorization': 'Bearer $accessToken',
    'Accept': 'application/json',
  });
  request.fields['driver_id'] = driverId;
  request.fields['document_type'] = documentType;
  if (qcToken != null && qcToken.isNotEmpty) {
    request.fields['qc_token'] = qcToken;
  }
  _addExpiry(request, expiryDate);
  _addPages(
    request,
    documentType: documentType,
    bytes: bytes,
    extraPages: extraPages,
    pageLabels: pageLabels,
  );
  return request;
}

/// `POST /driver/vehicle/{vehicle_id}/documents/{document_type}` — page 1 as
/// `file`, the optional `qc_token` from the instant check of page 1's bytes
/// (older servers ignore it), plus [extraPages] / [pageLabels].
http.MultipartRequest vehicleDocumentUploadRequest({
  required Uri url,
  required String accessToken,
  required String documentType,
  required Uint8List bytes,
  String? qcToken,
  List<Uint8List> extraPages = const [],
  List<String>? pageLabels,
  String? expiryDate,
}) {
  final request = http.MultipartRequest('POST', url);
  request.headers.addAll({
    'Authorization': 'Bearer $accessToken',
    'Accept': 'application/json',
  });
  if (qcToken != null && qcToken.isNotEmpty) {
    request.fields['qc_token'] = qcToken;
  }
  _addExpiry(request, expiryDate);
  _addPages(
    request,
    documentType: documentType,
    bytes: bytes,
    extraPages: extraPages,
    pageLabels: pageLabels,
  );
  return request;
}

/// `POST /drivers/documents/check` — nothing is stored. [vehicleId] (a
/// vehicle document) lets the read compare the plate to that car.
http.MultipartRequest documentCheckRequest({
  required Uri url,
  required String accessToken,
  required String documentType,
  required Uint8List bytes,
  String? vehicleId,
}) {
  final type = documentContentType(bytes);
  final request = http.MultipartRequest('POST', url);
  request.headers.addAll({
    'Authorization': 'Bearer $accessToken',
    'Accept': 'application/json',
  });
  request.fields['document_type'] = documentType;
  if (vehicleId != null && vehicleId.isNotEmpty) {
    request.fields['vehicle_id'] = vehicleId;
  }
  request.files.add(http.MultipartFile.fromBytes(
    'file',
    bytes,
    filename: _filename(documentType, type),
    contentType: type,
  ));
  return request;
}
