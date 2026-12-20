// Instant Support chat: AI / automated / staff labels, action chips and
// "Talk to a person". The driver app never says "AI" or "Automated".
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/chat/chat_service.dart';
import 'package:riden_driver_app/chat/chat_sheet.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/device_harness.dart' show installFakeSecureStorage;

class _FakeBooking extends GetxController implements BookingController {
  @override
  void markSupportMessagesRead() {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void prefs() {
  installFakeSecureStorage();
  SharedPreferences.setMockInitialValues(
      {'auth_token': 'a.b.c', 'user_id': 'driver-1'});
}

Map<String, Object?> msg(String id, String text,
        {String sender = 'driver-1', Map<String, Object?> extra = const {}}) =>
    {
      'id': id,
      'sender_id': sender,
      'text': text,
      'created_at': '2026-10-22T10:0${id.length}:00Z',
      ...extra,
    };

List<Map<String, Object?>> thread = [];
int humanStatus = 200;
int humanCalls = 0;

Future<void> open(WidgetTester tester, Future<void> Function() body) async {
  prefs();
  await http.runWithClient(() async {
    Get.put(AuthController());
    Get.put<BookingController>(_FakeBooking());
    ScreenUtil.configure(
        data: const MediaQueryData(size: Size(390, 844)),
        designSize: const Size(390, 844),
        splitScreenMode: false,
        minTextAdapt: false);
    await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
            body: ChatSheet(
                rideId: ChatService.supportSentinel,
                passengerName: 'Riden Support',
                onCallPressed: () {},
                onBackPressed: () {}))));
    await tester.pump(const Duration(seconds: 1));
    await body();
    await tester.pumpWidget(const SizedBox());
  }, () => MockClient((r) async {
        if (r.url.path.endsWith('/request-human')) {
          humanCalls++;
          return http.Response('{}', humanStatus);
        }
        if (r.method == 'GET') return http.Response(jsonEncode(thread), 200);
        return http.Response('{}', 200);
      }));
}

/// Every string the chat renders (Text and RichText).
Iterable<String> renderedStrings(WidgetTester tester) sync* {
  for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
    yield w.text.toPlainText();
  }
}

bool shows(WidgetTester tester, String s) =>
    renderedStrings(tester).any((t) => t == s);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;
  setUp(() {
    Get.reset();
    humanStatus = 200;
    humanCalls = 0;
  });

  group('parsing', () {
    test('sender_type, ai_actions and staff name are read tolerantly', () {
      prefs();
      Get.put(AuthController());
      final svc = ChatService();
      final ai = svc.parseMessage({
        'id': '1', 'sender_id': 'driver-1', 'text': 'hi', 'created_at': null,
        'sender_type': 'ai',
        'ai_actions': [
          {'type': 'lost_item', 'status': 'ok', 'ref_id': 'r1', 'label': 'Done'},
          {'status': 'failed'}, // no label: dropped
          'junk',
        ],
      }, 'driver-1');
      expect(ai.isAi, isTrue);
      expect(ai.isMe, isFalse, reason: 'server-authored, never "me"');
      expect(ai.aiActions.map((a) => a.label), ['Done']);
      final auto = svc.parseMessage(
          {'id': '2', 'text': 'x', 'sender_type': 'automated'}, 'driver-1');
      expect(auto.isAutomated, isTrue);
      final system = svc.parseMessage(
          {'id': '3', 'text': 'x', 'sender_type': 'system'}, 'driver-1');
      expect(system.isAutomated, isTrue);
      final staff = svc.parseMessage({
        'id': '4', 'text': 'x', 'sender_type': 'admin', 'sender_id': 'a1',
        'sender_name': 'Maya Singh',
      }, 'driver-1');
      expect(staff.isStaff, isTrue);
      expect(staff.senderName, 'Maya Singh');
    });

    test('fields absent = plain message as today', () {
      prefs();
      Get.put(AuthController());
      final m = ChatService().parseMessage(
          {'id': '1', 'sender_id': 'x', 'text': 'hello'}, 'driver-1');
      expect(m.isAi || m.isAutomated || m.isStaff, isFalse);
      expect(m.aiActions, isEmpty);
    });
  });

  group('chat screen', () {
    testWidgets('AI and automated render as plain "Riden Support", no AI wording',
        (t) async {
      thread = [
        msg('a', 'Why 44 trips?'),
        msg('bb', 'Three trips finished after the cutoff.',
            sender: 'bot', extra: {
              'sender_type': 'ai',
              'ai_actions': [
                {'type': 'trip_log', 'status': 'ok', 'ref_id': '', 'label': 'Trip log checked'},
                {'type': 'x', 'status': 'pending', 'ref_id': '', 'label': 'Review queued'},
                {'type': 'x', 'status': 'failed', 'ref_id': '', 'label': 'Reupload failed'},
                {'type': 'grant_next_trip_discount', 'status': 'ok', 'ref_id': '', 'label': '15% off next trip'},
              ],
            }),
        msg('ccc', 'We got your message and a teammate will reply.',
            sender: 'sys', extra: {'sender_type': 'automated'}),
      ];
      await open(t, () async {
        expect(shows(t, 'Riden Support'), isTrue);
        expect(find.byKey(const ValueKey('support-avatar')), findsNWidgets(2));
        expect(find.byIcon(Icons.auto_awesome), findsNothing);
        for (final s in renderedStrings(t)) {
          expect(RegExp(r'\bAI\b|Automated|assistant', caseSensitive: false)
              .hasMatch(s), isFalse, reason: 'rendered "$s"');
        }
        // chips: ok = check mark, muted = bare label, discount never shown
        expect(find.text('✓ Trip log checked'), findsOneWidget);
        expect(find.text('Review queued'), findsOneWidget);
        expect(find.text('Reupload failed'), findsOneWidget);
        expect(find.textContaining('15%'), findsNothing);
      });
    });

    testWidgets('human staff show "{first name} · Riden Support"', (t) async {
      thread = [
        msg('a', 'Hi'),
        msg('bb', 'On it.', sender: 'a1',
            extra: {'sender_type': 'admin', 'sender_name': 'Maya Singh'}),
        msg('ccc', 'Also here.', sender: 'a2',
            extra: {'sender_type': 'staff'}),
      ];
      await open(t, () async {
        expect(shows(t, 'Maya · Riden Support'), isTrue);
        expect(shows(t, 'Riden Support'), isTrue); // nameless staff fallback
        expect(find.byKey(const ValueKey('support-avatar')), findsNothing);
      });
    });

    testWidgets('fields absent: no labels, chips, avatars or Talk to a person',
        (t) async {
      thread = [
        msg('a', 'Hello'),
        msg('bb', 'Hi, how can we help?', sender: 'admin-9'),
      ];
      await open(t, () async {
        expect(find.text('Hello'), findsOneWidget);
        expect(find.text('Hi, how can we help?'), findsOneWidget);
        expect(shows(t, 'Riden Support'), isTrue); // only the header title
        expect(find.byKey(const ValueKey('support-avatar')), findsNothing);
        expect(find.byKey(const ValueKey('talk-to-person')), findsNothing);
        expect(find.text('Type your message'), findsOneWidget);
      });
    });

    testWidgets('Talk to a person: success shows the local line', (t) async {
      thread = [msg('bb', 'Hello', sender: 'bot', extra: {'sender_type': 'ai'})];
      await open(t, () async {
        expect(find.text('A teammate will reply shortly'), findsNothing);
        await t.tap(find.byKey(const ValueKey('talk-to-person')));
        await t.pump(const Duration(milliseconds: 300));
        expect(humanCalls, 1);
        expect(find.text('A teammate will reply shortly'), findsOneWidget);
        expect(find.byKey(const ValueKey('talk-to-person')), findsNothing);
      });
    });

    testWidgets('Talk to a person: 404 hides the link', (t) async {
      humanStatus = 404;
      thread = [msg('bb', 'Hello', sender: 'bot', extra: {'sender_type': 'automated'})];
      await open(t, () async {
        await t.tap(find.byKey(const ValueKey('talk-to-person')));
        await t.pump(const Duration(milliseconds: 300));
        expect(humanCalls, 1);
        expect(find.byKey(const ValueKey('talk-to-person')), findsNothing);
        expect(find.text('A teammate will reply shortly'), findsNothing);
      });
    });

    testWidgets('a new AI message arrives through the 5 s poll', (t) async {
      thread = [msg('a', 'Why 44 trips?')];
      await open(t, () async {
        expect(find.text('You did 47.'), findsNothing);
        thread = [
          ...thread,
          msg('bb', 'You did 47.', sender: 'bot', extra: {'sender_type': 'ai'}),
        ];
        await t.pump(const Duration(seconds: 5));
        await t.pump(const Duration(seconds: 1));
        expect(find.text('You did 47.'), findsOneWidget);
        expect(find.byKey(const ValueKey('talk-to-person')), findsOneWidget);
      });
    });
  });
}
