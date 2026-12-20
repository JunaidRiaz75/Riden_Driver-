// ComplaintController against a scripted server: the complaint thread
// endpoints and the create body (no booking_id — the API has no such field).

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/complaint_controller.dart';
import 'package:riden_driver_app/controllers/complaint_thread_controller.dart';

import '../support/device_harness.dart';

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  late Wire wire;
  late ComplaintController c;

  Map<String, dynamic> complaint({String status = 'pending'}) => {
        'id': 'c1',
        'complaint_number': 'CMP-1001',
        'submitted_by_role': 'driver',
        'complaint_type': 'payment',
        'title': 'Missing tip',
        'description': 'The tip from my last ride is missing.',
        'attachments': <String>[],
        'status': status,
        'priority': 'medium',
        'admin_response': null,
        'resolved_at': null,
        'created_at': '2026-10-01T10:00:00',
      };

  Map<String, dynamic> message(String id, String role, String text) => {
        'id': id,
        'complaint_id': 'c1',
        'sender_id': 'u1',
        'sender_role': role,
        'message_type': 'text',
        'text': text,
        'media_url': null,
        'file_name': null,
        'created_at': '2026-10-01T10:05:00',
      };

  setUp(() async {
    resetDeviceState({'is_logged_in': true, 'auth_token': 'access-1'});
    Get.reset();
    wire = Wire();
    final auth = Get.put(AuthController());
    await auth.ready;
    c = Get.put(ComplaintController());
  });

  test('fetchComplaint reads GET /driver/complaints/{id} into tickets', () async {
    final t = await withServer(
      wire,
      (req) => json(complaint(status: 'in_progress')),
      () => c.fetchComplaint('c1'),
    );
    final req = wire.to('GET /driver/complaints/c1').single;
    expect(req.headers['Authorization'], 'Bearer access-1');
    expect(t.status, 'in_progress');
    expect(c.tickets.single.complaintNumber, 'CMP-1001');
  });

  test('fetchComplaintMessages reads GET .../messages (a bare list)', () async {
    final list = await withServer(
      wire,
      (req) => json([
        message('m1', 'admin', 'Checking with finance.'),
        message('m2', 'driver', 'Thanks!'),
      ]),
      () => c.fetchComplaintMessages('c1'),
    );
    expect(wire.to('GET /driver/complaints/c1/messages'), hasLength(1));
    expect(list.map((m) => m.senderRole), ['admin', 'driver']);
  });

  test('sendComplaintMessage posts {text} to .../messages', () async {
    final m = await withServer(
      wire,
      (req) => json(message('m3', 'driver', 'Any update?')),
      () => c.sendComplaintMessage('c1', 'Any update?'),
    );
    final req = wire.to('POST /driver/complaints/c1/messages').single;
    expect(wire.bodyOf(req), {'text': 'Any update?'});
    expect(m.id, 'm3');
  });

  test('an API error becomes a ComplaintFailure with its detail', () async {
    await expectLater(
      withServer(
        wire,
        (req) => json({'detail': 'Complaint not found.'}, 404),
        () => c.fetchComplaintMessages('nope'),
      ),
      throwsA(isA<ComplaintFailure>()
          .having((e) => e.message, 'message', 'Complaint not found.')),
    );
  });

  test('submitComplaint sends only the schema fields (no booking_id)', () async {
    await withServer(
      wire,
      (req) => req.method == 'POST'
          ? json(complaint(), 201)
          : json({'items': [complaint()], 'total': 1, 'page': 1, 'limit': 20}),
      () async {
        try {
          await c.submitComplaint(
            complaintType: 'payment',
            subject: 'Missing tip',
            description: 'The tip from my last ride is missing.',
          );
        } catch (_) {
          // The result toast needs a screen; only the request matters here.
        }
      },
    );
    final body = wire.bodyOf(wire.to('POST /driver/complaints').single);
    expect(body.keys.toSet(), {'complaint_type', 'title', 'description'});
  });
}
