import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/complaint_thread_controller.dart';
import 'package:riden_driver_app/models/complaint_message.dart';
import 'package:riden_driver_app/models/support_ticket_model.dart';

import '../support/fake_periodic.dart';

class FakeApi implements ComplaintThreadApi {
  String? adminResponse;
  List<ComplaintMessage> server = [];
  Object? failReads;
  Object? failSend;
  int ticketReads = 0;
  int messageReads = 0;
  final sent = <String>[];

  @override
  Future<SupportTicketModel> fetchComplaint(String id) async {
    ticketReads++;
    if (failReads != null) throw failReads!;
    return SupportTicketModel(
      id: id,
      complaintType: 'payment',
      title: 'Missing tip',
      description: 'The tip from my last ride is missing.',
      status: 'in_progress',
      createdAt: '2026-10-01T10:00:00',
      adminResponse: adminResponse,
    );
  }

  @override
  Future<List<ComplaintMessage>> fetchComplaintMessages(String id) async {
    messageReads++;
    if (failReads != null) throw failReads!;
    return List.of(server);
  }

  @override
  Future<ComplaintMessage> sendComplaintMessage(String id, String text) async {
    if (failSend != null) throw failSend!;
    sent.add(text);
    final m = ComplaintMessage(
        id: 'srv-${sent.length}', senderRole: 'driver', text: text);
    server.add(m);
    return m;
  }
}

void main() {
  Get.testMode = true;

  late FakeApi api;
  late FakePeriodicFactory timers;
  late List<String> toasts;
  late ComplaintThreadController c;

  setUp(() {
    api = FakeApi();
    timers = FakePeriodicFactory();
    toasts = [];
    c = ComplaintThreadController(
      complaintId: 'c1',
      api: api,
      periodic: timers.call,
      toast: (title, message) => toasts.add('$title: $message'),
    );
  });

  tearDown(() => c.shutdown());

  test('opening reads the complaint and its messages', () async {
    api.server = [
      const ComplaintMessage(id: 'm1', senderRole: 'admin', text: 'Hi, checking.'),
    ];
    await c.start();
    expect(api.ticketReads, 1);
    expect(api.messageReads, 1);
    expect(c.loading.value, isFalse);
    expect(c.thread.map((m) => m.text), ['Hi, checking.']);
    expect(ComplaintThreadController.openFor('c1'), same(c));
  });

  test('support\'s admin_response shows even with no messages', () async {
    api.adminResponse = 'We refunded the tip.';
    await c.start();
    expect(c.thread.single.fromDriver, isFalse);
    expect(c.thread.single.text, 'We refunded the tip.');
  });

  test('the poll re-reads while open and stops on close', () async {
    await c.start();
    expect(timers.last.period, const Duration(seconds: 8));
    api.server = [
      const ComplaintMessage(id: 'm9', senderRole: 'admin', text: 'New reply'),
    ];
    timers.last.fire();
    await pumpEventQueue();
    expect(c.thread.single.text, 'New reply');

    c.shutdown();
    expect(timers.last.cancelled, isTrue);
    expect(ComplaintThreadController.openFor('c1'), isNull);
  });

  test('send posts the text and shows it straight away', () async {
    await c.start();
    final ok = await c.send('  Thanks, any ETA?  ');
    expect(ok, isTrue);
    expect(api.sent, ['Thanks, any ETA?']);
    expect(c.thread.single.fromDriver, isTrue);
    expect(c.thread.single.text, 'Thanks, any ETA?');
    await pumpEventQueue();
    // The follow-up read returns the server copy; still one message.
    expect(c.messages.length, 1);
  });

  test('blank text is not sent', () async {
    await c.start();
    expect(await c.send('   '), isFalse);
    expect(api.sent, isEmpty);
  });

  test('a failed send keeps the text (returns false) and says why', () async {
    await c.start();
    api.failSend = const ComplaintFailure('Complaint not found.');
    expect(await c.send('hello'), isFalse);
    expect(toasts.single, 'Message not sent: Complaint not found.');
    expect(c.sending.value, isFalse);
  });

  test('a first read that fails shows the reason; a later one keeps the thread',
      () async {
    api.failReads = const ComplaintFailure('Couldn\'t load the conversation.');
    await c.start();
    expect(c.loadError.value, 'Couldn\'t load the conversation.');

    api.failReads = null;
    api.server = [const ComplaintMessage(id: 'm1', senderRole: 'admin', text: 'Hi')];
    await c.reload();
    expect(c.loadError.value, isNull);

    api.failReads = Exception('offline');
    await c.reload();
    expect(c.loadError.value, isNull);
    expect(c.thread.single.text, 'Hi');
  });

  test('a reload asked for mid-read runs once more after it', () async {
    await c.start();
    final before = api.messageReads;
    final first = c.reload();
    final second = c.reload();
    await Future.wait([first, second]);
    expect(api.messageReads, before + 2);
  });
}
