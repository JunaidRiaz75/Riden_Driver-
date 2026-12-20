// Realtime chat: typing line, read ticks and ticket closure from socket
// frames instead of a poll or a history reload per frame.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/chat/chat_realtime.dart';
import 'package:riden_driver_app/chat/chat_service.dart';
import 'package:riden_driver_app/chat/chat_sheet.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart' show installFakeSecureStorage, resetDeviceState;

class _FakeBooking extends GetxController implements BookingController {
  @override
  void markSupportMessagesRead() {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeSocket extends Stream<dynamic> implements WebSocket {
  final _in = StreamController<dynamic>();
  bool closed = false;
  @override
  StreamSubscription<dynamic> listen(void Function(dynamic)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _in.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  void add(dynamic data) {}
  @override
  Future<dynamic> close([int? code, String? reason]) async => closed = true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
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

Object threadBody = <Object?>[];
int ticketCode = 404;
Object ticketBody = <String, Object?>{};
int ticketGets = 0;
int gets = 0;
int posts = 0;
// POST /support/messages/typing (the support chat's own typing indicator).
final typingSent = <bool>[];

Future<void> openChat(
  WidgetTester tester,
  String rideId,
  Future<void> Function() body,
) async {
  installFakeSecureStorage();
  SharedPreferences.setMockInitialValues(
      {'auth_token': 'a.b.c', 'user_id': 'driver-1'});
  gets = 0;
  posts = 0;
  typingSent.clear();
  ticketGets = 0;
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
                rideId: rideId,
                passengerName: 'Sam',
                onCallPressed: () {},
                onBackPressed: () {}))));
    await tester.pump(const Duration(seconds: 1));
    await body();
    await tester.pumpWidget(const SizedBox());
  }, () => MockClient((r) async {
        if (r.method == 'GET' && r.url.path.endsWith('/support/ticket')) {
          ticketGets++;
          return http.Response(jsonEncode(ticketBody), ticketCode);
        }
        if (r.method == 'GET') {
          gets++;
          return http.Response(jsonEncode(threadBody), 200);
        }
        if (r.method == 'POST' && r.url.path.endsWith('/typing')) {
          typingSent.add((jsonDecode(r.body) as Map)['is_typing'] == true);
          return http.Response('{"success":true}', 200);
        }
        if (r.method == 'POST' && !r.url.path.contains('/read')) posts++;
        return http.Response(jsonEncode(msg('9', 'sent')), 200);
      }));
}

Map<String, Object?> frame(String event, [Map<String, Object?> extra = const {}]) =>
    {'event': event, ...extra};

void send(Map<String, Object?> f) =>
    ChatRealtime.I.receive(Map<String, dynamic>.from(f));

/// Delivers a frame and lets the widget rebuild (stream events are async).
Future<void> push(WidgetTester tester, Map<String, Object?> f) async {
  send(f);
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump(const Duration(milliseconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  setUp(() {
    threadBody = <Object?>[];
    ticketCode = 404;
    ticketBody = <String, Object?>{};
    ChatService.resetTicketRouteMemo();
    ChatRealtime.I.socketConnected.value = false;
  });
  tearDown(() {
    ChatRealtime.I.socketConnected.value = false;
    Get.reset();
  });

  group('frame parsing', () {
    test('support and ride chat events, flat or under payload', () {
      final t = ChatRealtimeEvent.fromFrame(
          frame('support_typing', {'is_typing': true, 'user_id': 'a1'}))!;
      expect((t.kind, t.support, t.isTyping, t.userId),
          (ChatRealtimeKind.typing, true, true, 'a1'));
      final r = ChatRealtimeEvent.fromFrame({
        'event': 'messages_read',
        'payload': {'ride_id': 'r1', 'reader_id': 'p9'}
      })!;
      expect((r.kind, r.support, r.rideId, r.userId),
          (ChatRealtimeKind.read, false, 'r1', 'p9'));
      expect(ChatRealtimeEvent.fromFrame(frame('support_ticket_closed'))!.kind,
          ChatRealtimeKind.closed);
    });

    test('anything else is not a chat event', () {
      expect(ChatRealtimeEvent.fromFrame(frame('pong')), isNull);
      expect(ChatRealtimeEvent.parseRaw('not json'), isNull);
      expect(ChatRealtimeEvent.parseRaw('[1]'), isNull);
      expect(ChatRealtimeEvent.parseRaw('{"event":"typing","ride_id":"r1"}')!.rideId, 'r1');
    });

    test('a message is read by is_read or read_at', () {
      installFakeSecureStorage();
      SharedPreferences.setMockInitialValues({});
      Get.put(AuthController());
      final svc = ChatService();
      expect(svc.parseMessage({'is_read': true}, 'me').isRead, isTrue);
      expect(svc.parseMessage({'read_at': '2026-10-22T10:00:00Z'}, 'me').isRead, isTrue);
      expect(svc.parseMessage({'is_read': false, 'read_at': null}, 'me').isRead, isFalse);
    });
  });

  group('driver socket', () {
    setUp(() {
      resetDeviceState();
    });

    test('routes support_typing / read / closed / typing / messages_read to chats', () async {
      final got = <ChatRealtimeKind>[];
      final sub = ChatRealtime.I.events.listen((e) => got.add(e.kind));
      for (final e in [
        'support_typing',
        'support_messages_read',
        'support_ticket_closed',
        'typing',
        'messages_read',
        'support_message',
        'ride_message',
      ]) {
        DriverSocketService.I.handleFrameForTest(frame(e));
      }
      await pumpEventQueue();
      await sub.cancel();
      expect(got, [
        ChatRealtimeKind.typing,
        ChatRealtimeKind.read,
        ChatRealtimeKind.closed,
        ChatRealtimeKind.typing,
        ChatRealtimeKind.read,
        ChatRealtimeKind.message,
        ChatRealtimeKind.message,
      ]);
    });

    test('socketConnected follows the socket', () async {
      Get.reset();
      final auth = Get.put(AuthController());
      await auth.ready;
      auth.userId.value = 'driver-1';
      auth.token.value = 'a.b.c';
      final original = DriverSocketService.connector;
      DriverSocketService.connector = (u, {Map<String, dynamic>? headers}) async => _FakeSocket();
      DriverSocketService.I.ensureConnected();
      await pumpEventQueue(times: 20);
      expect(ChatRealtime.I.socketConnected.value, isTrue);
      DriverSocketService.I.disconnect();
      expect(ChatRealtime.I.socketConnected.value, isFalse);
      DriverSocketService.connector = original;
    });
  });

  group('support chat', () {
    testWidgets('typing line shows, hides on stop and after 5 s', (tester) async {
      await openChat(tester, ChatService.supportSentinel, () async {
        expect(find.text('Riden Support is typing…'), findsNothing);
        await push(tester, frame('support_typing', {'is_typing': true, 'user_id': 'admin-1'}));
        expect(find.text('Riden Support is typing…'), findsOneWidget);
        await push(tester, frame('support_typing', {'is_typing': false, 'user_id': 'admin-1'}));
        expect(find.text('Riden Support is typing…'), findsNothing);

        send(frame('support_typing', {'is_typing': true, 'user_id': 'admin-1'}));
        await tester.pump(const Duration(seconds: 4));
        expect(find.text('Riden Support is typing…'), findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('Riden Support is typing…'), findsNothing);
      });
    });

    testWidgets('the driver\'s own typing echo is ignored', (tester) async {
      await openChat(tester, ChatService.supportSentinel, () async {
        await push(tester, frame('support_typing', {'is_typing': true, 'user_id': 'driver-1'}));
        expect(find.text('Riden Support is typing…'), findsNothing);
      });
    });

    testWidgets('read ticks: sent, then read on support_messages_read', (tester) async {
      threadBody = [msg('1', 'hello')];
      await openChat(tester, ChatService.supportSentinel, () async {
        expect(find.byKey(const ValueKey('tick-sent')), findsOneWidget);
        expect(find.byKey(const ValueKey('tick-read')), findsNothing);
        await push(tester, frame('support_messages_read', {'reader_id': 'admin-1'}));
        expect(find.byKey(const ValueKey('tick-read')), findsOneWidget);
        expect(find.byKey(const ValueKey('tick-sent')), findsNothing);
      });
    });

    testWidgets('is_read on the message and last_staff_read_at both tick', (tester) async {
      threadBody = [
        msg('1', 'old'),
        msg('22', 'new'),
        msg('333', 'newest', extra: {'is_read': true}),
      ];
      ticketCode = 200;
      ticketBody = {
        'ticket_id': 't1',
        'status': 'open',
        'last_staff_read_at': '2026-10-22T10:02:30Z',
      };
      await openChat(tester, ChatService.supportSentinel, () async {
        // '1' (10:01) and '22' (10:02) are before the staff read; '333'
        // (10:03) is flagged is_read itself.
        expect(find.byKey(const ValueKey('tick-read')), findsNWidgets(3));
      });
    });

    testWidgets('a message sent after the read stays unread', (tester) async {
      threadBody = [msg('1', 'hello')];
      await openChat(tester, ChatService.supportSentinel, () async {
        await push(tester, frame('support_messages_read', {'reader_id': 'admin-1'}));
        threadBody = [msg('1', 'hello'), msg('22', 'again')];
        send(frame('support_message'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('tick-read')), findsOneWidget);
        expect(find.byKey(const ValueKey('tick-sent')), findsOneWidget);
      });
    });

    testWidgets('support_ticket_closed shows the closed state and stops polling', (tester) async {
      await openChat(tester, ChatService.supportSentinel, () async {
        await tester.pump(const Duration(seconds: 6));
        final before = gets;
        expect(before, greaterThan(1));
        await push(tester, frame('support_ticket_closed', {'ticket_id': 't1'}));
        expect(find.byKey(const ValueKey('chat-closed-note')), findsOneWidget);
        await tester.pump(const Duration(seconds: 40));
        expect(gets, before);
      });
    });

    testWidgets('GET /support/ticket status closed does the same', (tester) async {
      threadBody = [msg('1', 'bye')];
      ticketCode = 200;
      ticketBody = {'ticket_id': 't1', 'status': 'closed', 'last_staff_read_at': null};
      await openChat(tester, ChatService.supportSentinel, () async {
        expect(find.byKey(const ValueKey('chat-closed-note')), findsOneWidget);
        final before = gets;
        await tester.pump(const Duration(seconds: 40));
        expect(gets, before);
      });
    });

    testWidgets('a 404 from /support/ticket is remembered; frames still work', (tester) async {
      threadBody = [msg('1', 'hi')];
      await openChat(tester, ChatService.supportSentinel, () async {
        await tester.pump(const Duration(seconds: 11));
        expect(ticketGets, 1, reason: 'asked once, then never again');
        expect(gets, greaterThan(2));
        await push(tester, frame('support_messages_read', {'reader_id': 'a'}));
        expect(find.byKey(const ValueKey('tick-read')), findsOneWidget);
        await push(tester, frame('support_ticket_closed'));
        expect(find.byKey(const ValueKey('chat-closed-note')), findsOneWidget);
      });
    });

    testWidgets('the ticket is read after each history load (support only)', (tester) async {
      ticketCode = 200;
      ticketBody = {'status': 'open'};
      await openChat(tester, ChatService.supportSentinel, () async {
        await tester.pump(const Duration(seconds: 5));
        expect(ticketGets, gets);
      });
      ChatService.resetTicketRouteMemo();
      await openChat(tester, 'r1', () async {
        await tester.pump(const Duration(seconds: 5));
        expect(ticketGets, 0);
      });
    });

    testWidgets('sending after closure reopens the chat and polling', (tester) async {
      await openChat(tester, ChatService.supportSentinel, () async {
        await push(tester, frame('support_ticket_closed'));
        threadBody = <Object?>[];
        await tester.enterText(find.byType(TextField), 'hi again');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pump(const Duration(milliseconds: 300));
        expect(posts, 1);
        // Typing told support once; sending ends it without a "stopped".
        expect(typingSent, [true]);
        expect(find.byKey(const ValueKey('chat-closed-note')), findsNothing);
        final before = gets;
        await tester.pump(const Duration(seconds: 6));
        expect(gets, greaterThan(before));
      });
    });

    testWidgets('a support_message frame reloads the thread now', (tester) async {
      await openChat(tester, ChatService.supportSentinel, () async {
        final before = gets;
        send(frame('support_message'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(gets, before + 1);
      });
    });

    testWidgets('polls every 5 s without the socket, every 30 s with it', (tester) async {
      await openChat(tester, ChatService.supportSentinel, () async {
        var base = gets;
        await tester.pump(const Duration(seconds: 5));
        expect(gets, base + 1);

        ChatRealtime.I.socketConnected.value = true;
        await tester.pump(const Duration(milliseconds: 100));
        base = gets; // reconnect catch-up read happened
        await tester.pump(const Duration(seconds: 29));
        expect(gets, base, reason: 'no 5 s polling while the socket is up');
        await tester.pump(const Duration(seconds: 2));
        expect(gets, base + 1);

        ChatRealtime.I.socketConnected.value = false;
        await tester.pump(const Duration(milliseconds: 100));
        base = gets;
        await tester.pump(const Duration(seconds: 5));
        expect(gets, base + 1, reason: 'the 5 s poll is back');
      });
    });
  });

  group('ride chat', () {
    testWidgets('typing frames show a line, for this ride only, with no reload', (tester) async {
      await openChat(tester, 'r1', () async {
        final before = gets;
        await push(tester, frame('typing', {'ride_id': 'r2', 'is_typing': true, 'user_id': 'p1'}));
        expect(find.text('Sam is typing…'), findsNothing);
        await push(tester, frame('typing', {'ride_id': 'r1', 'is_typing': true, 'user_id': 'p1'}));
        expect(find.text('Sam is typing…'), findsOneWidget);
        await tester.pump(const Duration(seconds: 6));
        expect(find.text('Sam is typing…'), findsNothing);
        expect(gets, before + 1, reason: 'only the 5 s poll, no reload per frame');
      });
    });

    testWidgets('messages_read ticks the driver\'s messages without a reload', (tester) async {
      threadBody = [msg('1', 'on my way')];
      await openChat(tester, 'r1', () async {
        final before = gets;
        await push(tester, frame('messages_read', {'ride_id': 'r1', 'reader_id': 'p1'}));
        expect(find.byKey(const ValueKey('tick-read')), findsOneWidget);
        expect(gets, before);
      });
    });

    testWidgets('a ride_message frame reloads the history', (tester) async {
      await openChat(tester, 'r1', () async {
        final before = gets;
        send(frame('ride_message', {'ride_id': 'r1'}));
        await tester.pump(const Duration(milliseconds: 100));
        expect(gets, before + 1);
      });
    });

    testWidgets('a support frame does not touch a ride chat', (tester) async {
      await openChat(tester, 'r1', () async {
        send(frame('support_typing', {'is_typing': true, 'user_id': 'a1'}));
        await push(tester, frame('support_ticket_closed'));
        expect(find.byKey(const ValueKey('chat-typing-line')), findsNothing);
        expect(find.byKey(const ValueKey('chat-closed-note')), findsNothing);
      });
    });
  });
}
