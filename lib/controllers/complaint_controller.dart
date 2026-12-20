import 'dart:convert';
import 'dart:io';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:mime/mime.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/menu_summary_controller.dart';
import 'package:riden_driver_app/models/complaint_message.dart';
import 'package:riden_driver_app/models/support_ticket_model.dart';
import 'package:riden_driver_app/controllers/complaint_thread_controller.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

class ComplaintController extends GetxController implements ComplaintThreadApi {
  var isLoading = false.obs;
  var isFetchingTickets = false.obs;
  var tickets = <SupportTicketModel>[].obs;
  var fetchError = ''.obs;

  /// A complaint changed on the server (support replied, or staff changed
  /// its status — socket frame or push): an open thread re-reads now, and a
  /// complaints list that is loaded refreshes its badges.
  static void onComplaintChanged(String complaintId) {
    if (complaintId.isNotEmpty) {
      ComplaintThreadController.openFor(complaintId)?.reload();
    }
    if (!Get.isRegistered<ComplaintController>()) return;
    final list = Get.find<ComplaintController>();
    if (!list.isFetchingTickets.value) list.fetchComplaints();
  }

  // ─── Token helpers ───────────────────────────────────────────────────────────

  AuthController get _auth => Get.find<AuthController>();

  /// Clearest message from a FastAPI error body (string detail, or the first
  /// validation error of a 422 list) instead of a raw `[{...}]` dump.
  String? _readableError(dynamic data) {
    if (data is! Map) return null;
    final d = data['detail'];
    if (d is String && d.isNotEmpty) return d;
    if (d is List && d.isNotEmpty && d.first is Map) {
      final msg = (d.first as Map)['msg']?.toString();
      if (msg != null && msg.isNotEmpty) return msg.replaceFirst('Value error, ', '');
    }
    return data['message']?.toString();
  }

  String get _accessToken => _auth.token.value;

  Map<String, String> _headers(String token) => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  /// Refreshes the session through AuthController.refreshToken() — the one
  /// single-flight refresh (the backend rotates refresh tokens and treats a
  /// reused one as theft, so a private parallel refresh here could revoke
  /// the session) and the one place the refresh token is read from secure
  /// storage. Returns the new access token, or null when it could not.
  Future<String?> _refreshAccessToken() async {
    try {
      if (await _auth.refreshToken()) {
        final t = _auth.token.value;
        return t.isEmpty ? null : t;
      }
    } catch (e) {
      debugLog('❌ Token refresh error: $e');
    }
    return null;
  }

  /// Executes [requestFn] with the current token.
  /// If the response is 401, refreshes the token and retries once.
  /// Returns null if refresh fails (user must re-login).
  Future<http.Response?> _withAutoRefresh(
    Future<http.Response> Function(String token) requestFn,
  ) async {
    var token = _accessToken;
    var response = await requestFn(token);

    if (response.statusCode == 401) {
      debugLog('⚠️ 401 received – attempting token refresh...');
      final newToken = await _refreshAccessToken();

      if (newToken == null) {
        // A refused refresh is handled by AuthController.endRejectedSession
        // (sign-out + its own message); only say so for other failures.
        if (_auth.lastRefreshRejected) return null;
        RidenSnackbar.error(
          title: _auth.sessionEndedTitle,
          message: _auth.sessionWasReplaced
              ? _auth.sessionEndedMessage
              : 'Please log in again.',
        );
        return null;
      }

      // Retry with refreshed token
      response = await requestFn(newToken);
    }

    return response;
  }

  // ─── List Complaints ─────────────────────────────────────────────────────────

  /// Fetches all complaints for the current driver from GET /driver/complaints
  Future<void> fetchComplaints({int page = 1, int limit = 20}) async {
    isFetchingTickets.value = true;
    fetchError.value = '';
    try {
      final url = Uri.parse(ApiConstants.listComplaintsEndpoint)
          .replace(queryParameters: {
        'page': '$page',
        'limit': '$limit',
      });

      debugLog('📋 Fetching Complaints...');
      debugLog('URL: $url');

      final response = await _withAutoRefresh(
        (token) => http.get(url, headers: _headers(token)),
      );

      if (response == null) return; // Session expired

      // Status only: bodies carry complaint text and support replies (PII).
      debugLog('Complaints -> ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        List<dynamic> list;
        if (data is List) {
          list = data;
        } else if (data is Map) {
          // Backend returns a paginated envelope: {items, total, page, limit}.
          list = data['items'] ??
              data['data'] ??
              data['complaints'] ??
              data['support_tickets'] ??
              [];
        } else {
          list = [];
        }

        tickets.value = list
            .map((e) => SupportTicketModel.fromJson(
                e is Map<String, dynamic> ? e : Map<String, dynamic>.from(e)))
            .toList();

        tickets.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        debugLog('✅ Fetched ${tickets.length} complaints');
      } else {
        final data = json.decode(response.body);
        fetchError.value =
            data['detail']?.toString() ?? 'Failed to load complaints';
        debugLog('❌ ${fetchError.value}');
      }
    } catch (e) {
      debugLog('❌ Fetch Complaints Exception: $e');
      fetchError.value = 'Connection error. Please try again.';
    } finally {
      isFetchingTickets.value = false;
    }
  }

  // ─── Submit Complaint ────────────────────────────────────────────────────────

  /// Creates a new complaint via POST /driver/complaints, then optionally
  /// uploads [proof] via POST /driver/complaints/{id}/attachments.
  Future<bool> submitComplaint({
    required String complaintType,
    required String subject, // maps to 'title' in the FastAPI schema
    required String description,
    File? proof,
  }) async {
    isLoading.value = true;
    try {
      final Map<String, dynamic> body = {
        'complaint_type': complaintType,
        'title': subject,
        'description': description,
        // No booking/ride link: CreateComplaintRequest has no such field and
        // the API drops anything else.
      };

      debugLog('🚀 Submitting Complaint...');
      debugLog('URL: ${ApiConstants.createComplaintEndpoint}');

      final bodyStr = json.encode(body);

      final response = await _withAutoRefresh(
        (token) => http.post(
          Uri.parse(ApiConstants.createComplaintEndpoint),
          headers: _headers(token),
          body: bodyStr,
        ),
      );

      if (response == null) return false; // Session expired

      debugLog('Complaint submit -> ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        // Upload attachment if provided
        if (proof != null) {
          final responseData = json.decode(response.body);
          final complaintId =
              (responseData['id'] ?? responseData['data']?['id'])?.toString();

          if (complaintId != null) {
            final uploaded = await _uploadAttachment(complaintId, proof);
            if (!uploaded) {
              RidenSnackbar.warning(
                title: 'Partial Success',
                message: 'Complaint submitted but attachment upload failed.',
              );
            }
          }
        }

        RidenSnackbar.success(
          title: 'Success',
          message: 'Complaint submitted successfully',
        );
        AppNotify.log(
          'Complaint Submitted',
          'Your complaint was submitted to support.',
          type: 'complaint',
        );
        fetchComplaints();
        if (Get.isRegistered<MenuSummaryController>()) {
          Get.find<MenuSummaryController>().invalidate();
        }
        return true;
      } else {
        final data = json.decode(response.body);
        RidenSnackbar.error(
          title: 'Error',
          message: _readableError(data) ?? 'Failed to submit complaint',
        );
        return false;
      }
    } catch (e) {
      debugLog('Complaint Submission Error: $e');
      RidenSnackbar.error(
        title: 'Error',
        message: 'Connection error. Please try again.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  // ─── Upload Attachment ───────────────────────────────────────────────────────

  Future<bool> _uploadAttachment(String complaintId, File file) async {
    try {
      final url = Uri.parse(
          ApiConstants.uploadComplaintAttachmentEndpoint(complaintId));

      debugLog('📎 Uploading attachment for complaint $complaintId...');

      final mimeType = lookupMimeType(file.path) ?? 'application/octet-stream';
      final parts = mimeType.split('/');

      Future<http.StreamedResponse> buildRequest(String token) async {
        final request = http.MultipartRequest('POST', url)
          ..headers['Authorization'] = 'Bearer $token'
          ..headers['Accept'] = 'application/json'
          ..files.add(await http.MultipartFile.fromPath(
            'file',
            file.path,
            contentType: MediaType(parts[0], parts[1]),
          ));
        return request.send();
      }

      var streamed = await buildRequest(_accessToken);
      var statusCode = streamed.statusCode;
      // The body is not logged (PII); drain it so the connection is freed.
      await streamed.stream.drain<void>();

      if (statusCode == 401) {
        debugLog('⚠️ Attachment 401 – refreshing token...');
        final newToken = await _refreshAccessToken();
        if (newToken != null) {
          streamed = await buildRequest(newToken);
          statusCode = streamed.statusCode;
          await streamed.stream.drain<void>();
        }
      }

      debugLog('Attachment Upload Status: $statusCode');
      return statusCode == 200 || statusCode == 201;
    } catch (e) {
      debugLog('❌ Attachment Upload Error: $e');
      return false;
    }
  }

  // ─── One complaint + its conversation with support ─────────────────────────

  /// GET /driver/complaints/{id}. The fresh copy replaces (or joins) the one
  /// in [tickets], so the detail sheet's status badge follows the server.
  @override
  Future<SupportTicketModel> fetchComplaint(String id) async {
    final response = await _withAutoRefresh(
      (token) => http.get(
        Uri.parse(ApiConstants.complaintDetailsEndpoint(id)),
        headers: _headers(token),
      ),
    );
    final data = _decodeOrThrow(response, 'Couldn\'t load this complaint.');
    final ticket = SupportTicketModel.fromJson(Map<String, dynamic>.from(data));
    final i = tickets.indexWhere((t) => t.id == ticket.id);
    if (i >= 0) {
      tickets[i] = ticket;
    } else {
      tickets.insert(0, ticket);
    }
    return ticket;
  }

  /// GET /driver/complaints/{id}/messages — oldest first.
  @override
  Future<List<ComplaintMessage>> fetchComplaintMessages(String id) async {
    final response = await _withAutoRefresh(
      (token) => http.get(
        Uri.parse(ApiConstants.complaintMessagesEndpoint(id)),
        headers: _headers(token),
      ),
    );
    return ComplaintMessage.listFromJson(
        _decodeOrThrow(response, 'Couldn\'t load the conversation.'));
  }

  /// POST /driver/complaints/{id}/messages with `{text}`.
  @override
  Future<ComplaintMessage> sendComplaintMessage(String id, String text) async {
    final body = json.encode({'text': text});
    final response = await _withAutoRefresh(
      (token) => http.post(
        Uri.parse(ApiConstants.complaintMessagesEndpoint(id)),
        headers: _headers(token),
        body: body,
      ),
    );
    final data = _decodeOrThrow(response, 'Message not sent. Please try again.');
    return ComplaintMessage.fromJson(Map<String, dynamic>.from(data as Map));
  }

  /// The decoded 2xx body, or a [ComplaintFailure] carrying the API's reason
  /// (or [fallback]). A null response means the session expired.
  dynamic _decodeOrThrow(http.Response? response, String fallback) {
    if (response == null) throw const ComplaintFailure('Please log in again.');
    dynamic data;
    try {
      data = json.decode(response.body);
    } catch (_) {}
    if (response.statusCode >= 200 && response.statusCode < 300 && data != null) {
      return data;
    }
    throw ComplaintFailure(_readableError(data) ?? fallback);
  }

  // ─── Legacy alias ────────────────────────────────────────────────────────────

  Future<void> fetchSupportTickets() => fetchComplaints();
}
