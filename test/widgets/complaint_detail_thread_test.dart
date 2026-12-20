// The complaint detail sheet shows the real conversation (no canned
// "Support" bubble) and its send box posts to the thread.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Menu/Complaint/complaint_detail.dart';
import 'package:riden_driver_app/controllers/complaint_controller.dart';
import 'package:riden_driver_app/models/complaint_message.dart';
import 'package:riden_driver_app/models/support_ticket_model.dart';

class FakeComplaintController extends ComplaintController {
  final server = <ComplaintMessage>[];
  final sent = <String>[];
  int reads = 0;

  @override
  Future<SupportTicketModel> fetchComplaint(String id) async {
    reads++;
    final t = SupportTicketModel(
      id: id,
      complaintNumber: 'CMP-1001',
      complaintType: 'payment',
      title: 'Missing tip',
      description: 'The tip from my last ride is missing.',
      status: 'in_progress',
      createdAt: '2026-10-01T10:00:00',
    );
    tickets.assignAll([t]);
    return t;
  }

  @override
  Future<List<ComplaintMessage>> fetchComplaintMessages(String id) async =>
      List.of(server);

  @override
  Future<ComplaintMessage> sendComplaintMessage(String id, String text) async {
    sent.add(text);
    final m = ComplaintMessage(id: 's${sent.length}', senderRole: 'driver', text: text);
    server.add(m);
    return m;
  }
}

void main() {
  Get.testMode = true;

  testWidgets('real thread, sending works, no canned reply', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Get.reset();
    final c = Get.put<ComplaintController>(FakeComplaintController())
        as FakeComplaintController;
    c.server.add(const ComplaintMessage(
        id: 'm1', senderRole: 'admin', text: 'Checking with finance.'));

    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, _) => GetMaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: ComplaintDetailSheet(
            onHomePressed: () {},
            onMenuPressed: () {},
            onBackPressed: () {},
            onActionPressed: () {},
            currentActionText: '',
            ticketId: 'c1',
          ),
        ),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(c.reads, 1);
    expect(find.text('Missing tip'), findsOneWidget);
    expect(find.text('CMP-1001'), findsOneWidget);
    expect(find.text('The tip from my last ride is missing.'), findsOneWidget);
    expect(find.text('Checking with finance.'), findsOneWidget);
    expect(find.text('Support'), findsOneWidget);
    expect(find.textContaining('Thank you for contacting us'), findsNothing);
    expect(find.textContaining('Booking'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Any update?');
    await tester.tap(find.byKey(const Key('complaint_send')));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(c.sent, ['Any update?']);
    expect(find.text('Any update?'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);

    // The sheet polls while open; leaving stops it.
    await tester.pump(const Duration(seconds: 9));
    expect(c.reads, greaterThanOrEqualTo(2));
    await tester.pumpWidget(const SizedBox());
  });
}
