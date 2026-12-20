import 'dart:convert';
import 'dart:io';

import '../utils/image_type.dart';

import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/models/lost_item.dart' show parseLostItemTime;

/// A lost & found case on one trip, as the driver sees it.
class LostFoundCase {
  final String id;
  final String caseNumber;

  /// open | connected | returned | rejected | closed
  final String status;

  /// Support re-opened the trip's chat and call and the window is live.
  final bool chatOpen;
  final DateTime? connectedUntil;
  final List<String> myMessages;

  /// The passenger also reported this trip (support sees their text).
  final bool otherPartyReported;

  /// Support's reason when they rejected or closed the case.
  final String? note;
  final bool canAddReport;

  const LostFoundCase({
    required this.id,
    required this.caseNumber,
    required this.status,
    required this.chatOpen,
    required this.connectedUntil,
    required this.myMessages,
    required this.otherPartyReported,
    required this.note,
    required this.canAddReport,
  });

  bool get isActive => status == 'open' || status == 'connected';

  factory LostFoundCase.fromJson(Map<String, dynamic> j) => LostFoundCase(
        id: j['id']?.toString() ?? '',
        caseNumber: j['case_number']?.toString() ?? '',
        status: j['status']?.toString() ?? 'open',
        chatOpen: j['chat_open'] == true,
        connectedUntil: j['connected_until'] == null
            ? null
            : parseLostItemTime(j['connected_until'])?.toLocal(),
        myMessages: (j['my_reports'] as List? ?? const [])
            .whereType<Map>()
            .map((r) => r['message']?.toString() ?? '')
            .toList(),
        otherPartyReported: j['other_party_reported'] == true,
        note: j['note']?.toString(),
        canAddReport: j['can_add_report'] == true,
      );
}

/// GET /rides/{id}/lost-found: whether this trip can be reported, and its case.
class LostFoundTrip {
  final bool canReport;
  final LostFoundCase? kase;
  const LostFoundTrip({required this.canReport, this.kase});
}

class LostFoundException implements Exception {
  final String message;
  LostFoundException(this.message);
  @override
  String toString() => message;
}

/// REST client for trip lost & found:
///   GET  /rides/{id}/lost-found
///   POST /rides/{id}/lost-found        {message}   (drivers report "found")
///   POST /rides/{id}/lost-found/photo  (multipart `file`)
class LostFoundService {
  /// Bumped when a lost & found push arrives, so an open trip sheet
  /// re-reads its case (there's no ride socket once a trip is over).
  static final RxInt changes = 0.obs;

  String get _token => Get.find<AuthController>().token.value;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (_token.isNotEmpty) 'Authorization': 'Bearer $_token',
      };

  Uri _uri(String rideId, [String tail = '']) =>
      Uri.parse('${ApiConstants.lostFoundEndpoint(rideId)}$tail');

  static String _reason(http.Response res) {
    try {
      final d = json.decode(res.body);
      if (d is Map && d['detail'] is String) return d['detail'] as String;
    } catch (_) {}
    return 'Something went wrong (${res.statusCode}). Please try again.';
  }

  Future<LostFoundTrip> forTrip(String rideId) async {
    // Refreshes an expired session and retries once (read on every trip open).
    final res = await authedGet(_uri(rideId), timeout: const Duration(seconds: 15));
    if (res.statusCode != 200) throw LostFoundException(_reason(res));
    final m = json.decode(res.body) as Map<String, dynamic>;
    final c = m['case'];
    return LostFoundTrip(
      canReport: m['can_report'] == true,
      kase: c is Map<String, dynamic> ? LostFoundCase.fromJson(c) : null,
    );
  }

  Future<LostFoundCase> report(String rideId, String message) async {
    final res = await http
        .post(_uri(rideId), headers: _headers, body: json.encode({'message': message}))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw LostFoundException(_reason(res));
    return LostFoundCase.fromJson(json.decode(res.body) as Map<String, dynamic>);
  }

  Future<LostFoundCase> addPhoto(String rideId, File file) async {
    // Declare the real image type: fromPath alone sends
    // application/octet-stream, which the API refuses.
    final bytes = await file.readAsBytes();
    final type = imageTypeOf(bytes);
    if (type == null) {
      throw LostFoundException('Please use a JPEG or PNG photo.');
    }
    final req = http.MultipartRequest('POST', _uri(rideId, '/photo'))
      ..headers['Authorization'] = 'Bearer $_token'
      ..files.add(http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: type.subtype == 'png' ? 'photo.png' : 'photo.jpg',
        contentType: type,
      ));
    final streamed = await req.send().timeout(const Duration(seconds: 30));
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode != 200) throw LostFoundException(_reason(res));
    return LostFoundCase.fromJson(json.decode(res.body) as Map<String, dynamic>);
  }
}
