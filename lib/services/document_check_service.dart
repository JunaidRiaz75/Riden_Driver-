import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/utils/document_upload.dart';
import 'package:riden_driver_app/utils/image_type.dart';

/// Sends one check; returns the server's response.
typedef DocumentCheckSender = Future<http.Response> Function(
  String documentType,
  Uint8List bytes,
);

/// As [DocumentCheckSender], with the car a vehicle document is for.
typedef DocumentCheckVehicleSender = Future<http.Response> Function(
  String documentType,
  Uint8List bytes,
  String? vehicleId,
);

/// The instant per-slot photo check (Phase K Item 4):
/// `POST /drivers/documents/check`. Advice only — every failure here
/// (timeout, offline, 5xx, a file docqc can't read) answers
/// `checked: false` and the driver uploads normally.
class DocumentCheckService {
  DocumentCheckService({
    DocumentCheckSender? send,
    DocumentCheckVehicleSender? sendFor,
    this.timeout = const Duration(seconds: 20),
  }) : _send = sendFor ??
            (send != null ? (t, b, _) => send(t, b) : _defaultSend);

  static DocumentCheckService I = DocumentCheckService();

  final DocumentCheckVehicleSender _send;

  /// The server gives docqc 8 s and, when it is on, the assistant's read
  /// 12 s in parallel; this covers the longer one plus the upload. A
  /// timeout answers `checked: false` (no advice, Submit) as before.
  final Duration timeout;

  Future<DocumentCheckResult> check({
    required String documentType,
    required Uint8List bytes,
    String? vehicleId,
  }) async {
    // docqc reads JPEG / PNG only; anything else is reviewed by a person.
    if (imageTypeOf(bytes) == null) {
      return DocumentCheckResult.unchecked('not_checked_type');
    }
    try {
      final res = await _send(documentType, bytes, vehicleId).timeout(timeout);
      if (res.statusCode != 200) {
        return DocumentCheckResult.unchecked('unavailable');
      }
      return DocumentCheckResult.parse(jsonDecode(res.body));
    } on TimeoutException {
      return DocumentCheckResult.unchecked('timeout');
    } catch (_) {
      return DocumentCheckResult.unchecked('unavailable');
    }
  }

  static Future<http.Response> _defaultSend(
    String documentType,
    Uint8List bytes,
    String? vehicleId,
  ) async {
    final auth = Get.find<AuthController>();
    Future<http.Response> once() async {
      final req = documentCheckRequest(
        url: Uri.parse(ApiConstants.driverDocumentCheckEndpoint),
        accessToken: auth.token.value,
        documentType: documentType,
        bytes: bytes,
        vehicleId: vehicleId,
      );
      return http.Response.fromStream(await req.send());
    }

    var res = await once();
    if (res.statusCode == 401 && await auth.refreshToken()) res = await once();
    return res;
  }
}

enum DocumentCheckPhase { idle, checking, done }

/// The check for the photo on the confirmation sheet. A retake starts a new
/// check; an older answer that arrives late is dropped.
class DocumentCheckController extends ChangeNotifier {
  DocumentCheckController({
    required this.documentType,
    this.vehicleId,
    DocumentCheckService? service,
  }) : _service = service ?? DocumentCheckService.I;

  final String documentType;

  /// The car a vehicle document is for (the read compares its plate).
  final String? vehicleId;
  final DocumentCheckService _service;

  DocumentCheckPhase phase = DocumentCheckPhase.idle;
  DocumentCheckResult? result;
  int _generation = 0;
  bool _disposed = false;

  bool get checking => phase == DocumentCheckPhase.checking;
  bool get advisesRetake => result?.advisesRetake ?? false;

  /// The token to send with the upload of the checked bytes, or null
  /// (the answer only carries one when docqc or the assistant checked).
  String? get qcToken => result?.qcToken;

  Future<DocumentCheckResult> run(Uint8List bytes) async {
    final gen = ++_generation;
    phase = DocumentCheckPhase.checking;
    result = null;
    _notify();
    final r = await _service.check(
      documentType: documentType,
      bytes: bytes,
      vehicleId: vehicleId,
    );
    if (gen == _generation && !_disposed) {
      result = r;
      phase = DocumentCheckPhase.done;
      _notify();
    }
    return r;
  }

  /// Nothing to check (page 1 removed, or a PDF): drop any answer, and
  /// any check still on its way.
  void reset() {
    _generation++;
    phase = DocumentCheckPhase.idle;
    result = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// "The document checklist changed" — a review push, an upload elsewhere.
/// Open document screens listen and re-read the checklist.
class DocumentChecklistSignal {
  const DocumentChecklistSignal._();

  static final changes = ValueNotifier<int>(0);

  static void bump() => changes.value++;
}
