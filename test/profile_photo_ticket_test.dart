import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/utils/profile_photo_ticket.dart';

void main() {
  final uri = Uri.parse('https://api.example/uploads/profile-photo/ticket');

  test('returns the ticket from the API', () async {
    final client = MockClient((req) async {
      expect(req.method, 'POST');
      expect(req.url, uri);
      return http.Response(
          jsonEncode({'ticket': 'ppt1.a.1.b', 'expires_in': 900, 'expires_at': '2026-10-10T12:00:00'}), 200);
    });
    expect(await fetchProfilePhotoTicket(uri, client: client), 'ppt1.a.1.b');
  });

  test('404 (older API) and failures fall back to no ticket', () async {
    expect(await fetchProfilePhotoTicket(uri, client: MockClient((_) async => http.Response('{"detail":"Not Found"}', 404))), isNull);
    expect(await fetchProfilePhotoTicket(uri, client: MockClient((_) async => http.Response('nope', 200))), isNull);
    expect(await fetchProfilePhotoTicket(uri, client: MockClient((_) async => http.Response('{"detail":"x"}', 429))), isNull);
    expect(await fetchProfilePhotoTicket(uri, client: MockClient((_) async => throw Exception('offline'))), isNull);
  });

  test('error codes that a fresh ticket can fix', () {
    String body(String code) => jsonEncode({'detail': {'code': code, 'message': 'm'}});
    expect(ticketRetryCodes.contains(uploadErrorCode(body('PROFILE_PHOTO_TICKET_USED'))), isTrue);
    expect(ticketRetryCodes.contains(uploadErrorCode(body('PROFILE_PHOTO_TICKET_INVALID'))), isTrue);
    expect(ticketRetryCodes.contains(uploadErrorCode(body('PROFILE_PHOTO_RATE_LIMITED'))), isFalse);
    expect(uploadErrorCode('{"detail":"plain"}'), isNull);
    expect(uploadErrorCode('not json'), isNull);
  });

  test('quarantined URLs are not shown as the avatar', () {
    expect(isQuarantinedPhotoUrl('/uploads/quarantine/profile-photos/a.jpg'), isTrue);
    expect(isQuarantinedPhotoUrl('/uploads/profile-photos/a.jpg'), isFalse);
    expect(isQuarantinedPhotoUrl(null), isFalse);
  });
}
