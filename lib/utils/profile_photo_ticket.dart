import 'dart:convert';

import 'package:http/http.dart' as http;

/// Pre-signup profile photo ticket (API Phase K Item 9).
///
/// POST /uploads/profile-photo/ticket returns a short-lived, single-use
/// ticket that the signup photo upload carries (form field `ticket`). With a
/// ticket the API keeps the photo private until /auth/register (or
/// /auth/complete-driver-enrollment) claims it. Returns null when the API
/// has no ticket endpoint yet (404), or on any other failure: the upload
/// then goes without one, which the API accepts until
/// PROFILE_PHOTO_TICKET_REQUIRED is switched on.
Future<String?> fetchProfilePhotoTicket(
  Uri uri, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final c = client ?? http.Client();
  try {
    final res = await c.post(uri, headers: const {'Accept': 'application/json'}).timeout(timeout);
    if (res.statusCode != 200 && res.statusCode != 201) return null;
    final body = json.decode(res.body);
    final ticket = body is Map ? body['ticket'] : null;
    return ticket is String && ticket.isNotEmpty ? ticket : null;
  } catch (_) {
    return null;
  } finally {
    if (client == null) c.close();
  }
}

/// Error codes on which a fresh ticket (one retry) can fix the upload.
const ticketRetryCodes = {
  'PROFILE_PHOTO_TICKET_INVALID',
  'PROFILE_PHOTO_TICKET_USED',
  'PROFILE_PHOTO_TICKET_REQUIRED',
};

/// The `detail.code` of an API error body, or null.
String? uploadErrorCode(String body) {
  try {
    final detail = json.decode(body)['detail'];
    if (detail is Map && detail['code'] is String) return detail['code'] as String;
  } catch (_) {}
  return null;
}

/// A quarantined upload URL is private until the registration claims it, so
/// it can't be shown as the avatar; the profile refresh brings the public one.
bool isQuarantinedPhotoUrl(String? url) =>
    url != null && url.contains('/uploads/quarantine/');
