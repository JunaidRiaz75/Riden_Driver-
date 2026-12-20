import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_chat_controller.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_notice.dart';
import 'package:riden_driver_app/services/lost_item_inbox.dart';
import 'package:riden_driver_app/services/lost_item_push.dart';
import 'package:riden_driver_app/services/notification_router.dart';

import 'support/lost_item_fakes.dart';

RemoteMessage _push(
  String type, {
  String ride = 'ride-1',
  String caseId = 'case-1',
  String? id,
  bool useEventKey = false,
}) => RemoteMessage(
  messageId: id,
  data: {
    useEventKey ? 'event' : 'type': type,
    if (ride.isNotEmpty) 'ride_id': ride,
    'case_id': caseId,
  },
);

void main() {
  final originalBusy = LostItemPush.isBusy;
  final originalOpen = LostItemPush.openChat;
  final originalNotice = LostItemPush.showNotice;
  final originalNow = LostItemPush.now;
  final originalHomeBusy = LostItemPush.homeBusy;

  late List<String> opened;
  late List<LostItemNotice> notices;
  late bool busy;
  late DateTime clock;

  setUp(() {
    opened = [];
    notices = [];
    busy = false;
    clock = t0;
    LostItemPush.isBusy = () => busy;
    LostItemPush.openChat = opened.add;
    LostItemPush.showNotice = notices.add;
    LostItemPush.now = () => clock;
    LostItemPush.resetForTest();
    LostItemInbox.I.clear();
    NotificationRouter.dispatchPending(); // drain any held launch message
  });

  tearDown(() {
    LostItemPush.isBusy = originalBusy;
    LostItemPush.openChat = originalOpen;
    LostItemPush.showNotice = originalNotice;
    LostItemPush.now = originalNow;
    LostItemPush.homeBusy = originalHomeBusy;
  });

  group('payload recognition', () {
    test('the three kinds, from "type" or "event"', () {
      expect(LostItemPush.isLostItemKind('LOST_ITEM'), isTrue);
      expect(LostItemPush.isLostItemKind('LOST_ITEM_MESSAGE'), isTrue);
      expect(LostItemPush.isLostItemKind('LOST_ITEM_RESOLVED'), isTrue);
      expect(LostItemPush.isLostItemKind('lost_found'), isFalse);
      expect(LostItemPush.isLostItemKind('ride'), isFalse);
      expect(NotificationRouter.kindOf(_push('LOST_ITEM').data), 'LOST_ITEM');
      expect(
        NotificationRouter.kindOf(_push('LOST_ITEM', useEventKey: true).data),
        'LOST_ITEM',
      );
    });

    test('a payload with no ride is not consumed (nothing to open)', () {
      final consumed = NotificationRouter.handle(
        _push('LOST_ITEM', ride: ''),
        opened: true,
      );
      expect(consumed, isFalse);
      expect(opened, isEmpty);
      expect(notices, isEmpty);
    });

    test('other payloads are untouched by the lost-item handler', () {
      expect(
        NotificationRouter.handleLostItem({
          'type': 'tip_received',
          'ride_id': 'r',
        }, opened: true),
        isFalse,
      );
      expect(opened, isEmpty);
      expect(notices, isEmpty);
    });
  });

  group('LOST_ITEM when the driver is idle', () {
    test('tap on the notification (app in background) opens the chat', () {
      final handled = NotificationRouter.handle(
        _push('LOST_ITEM'),
        opened: true,
      );
      expect(handled, isTrue);
      expect(opened, ['ride-1']);
      expect(notices, isEmpty);
      expect(
        LostItemInbox.I.contains('ride-1'),
        isFalse,
        reason: 'it was opened',
      );
    });

    test('cold start replays the launch notification into the chat', () {
      NotificationRouter.holdLaunchMessage(_push('LOST_ITEM'));
      expect(NotificationRouter.hasPending, isTrue);
      expect(opened, isEmpty, reason: 'nothing happens until a screen exists');

      NotificationRouter.dispatchPending();
      expect(opened, ['ride-1']);
      NotificationRouter.dispatchPending(); // consumed: a second call is a no-op
      expect(opened, ['ride-1']);
    });

    test(
      'foreground shows a notice with an Open action and does not navigate',
      () {
        final handled = NotificationRouter.handle(
          _push('LOST_ITEM', id: 'fcm-1'),
        );
        expect(handled, isTrue, reason: 'consumed: no generic snackbar on top');
        expect(opened, isEmpty);
        expect(notices, hasLength(1));
        expect(notices.single.rideId, 'ride-1');
        expect(notices.single.canOpen, isTrue);
        expect(notices.single.title, 'Lost item reported');
        expect(
          notices.single.message,
          contains('left something in your vehicle'),
        );
        expect(
          LostItemInbox.I.contains('ride-1'),
          isTrue,
          reason: 'banner entry until opened',
        );

        notices.single.onOpen!(); // the driver taps "Open"
        expect(opened, ['ride-1']);
        expect(LostItemInbox.I.contains('ride-1'), isFalse);
      },
    );

    test(
      'a tap right after the same push (cold start + opened-app) opens once',
      () {
        NotificationRouter.handle(_push('LOST_ITEM'), coldStart: true);
        NotificationRouter.handle(_push('LOST_ITEM'), opened: true);
        expect(opened, ['ride-1']);

        clock = clock.add(const Duration(seconds: 5));
        NotificationRouter.handle(_push('LOST_ITEM'), opened: true);
        expect(opened, [
          'ride-1',
          'ride-1',
        ], reason: 'a later tap is a new intent');
      },
    );

    test('a tap in the bell opens the chat', () {
      expect(NotificationRouter.openFromData(_push('LOST_ITEM').data), isTrue);
      expect(opened, ['ride-1']);
    });

    test(
      'a chat already on screen is refreshed, not opened a second time',
      () async {
        final repo = FakeLostItemRepo()..thread = makeCase(chatEnabled: false);
        final c = LostItemChatController(
          rideId: 'ride-1',
          repo: repo,
          realtime: FakeRealtime(),
          periodic: FakePoller().create,
          toast: (_, _) {},
          onIncomingMessage: () {},
        );
        await c.start();
        final before = repo.fetchCalls;

        NotificationRouter.handle(_push('LOST_ITEM'), opened: true);
        await pumpEventQueue();
        expect(opened, isEmpty);
        expect(notices, isEmpty);
        expect(repo.fetchCalls, greaterThan(before));
        c.shutdown();
      },
    );
  });

  group('LOST_ITEM during an active ride: banner/notice, never navigation', () {
    setUp(() => busy = true);

    test('tap on the notification does not open the chat', () {
      final handled = NotificationRouter.handle(
        _push('LOST_ITEM'),
        opened: true,
      );
      expect(handled, isTrue);
      expect(opened, isEmpty);
      expect(notices, hasLength(1));
      expect(
        notices.single.canOpen,
        isFalse,
        reason: 'no Open action mid-ride',
      );
      expect(notices.single.message, contains('after your ride'));
      expect(
        LostItemInbox.I.contains('ride-1'),
        isTrue,
        reason: 'parked for the home banner',
      );
    });

    test('cold start into a live ride does not open the chat either', () {
      NotificationRouter.holdLaunchMessage(_push('LOST_ITEM'));
      NotificationRouter.dispatchPending();
      expect(opened, isEmpty);
      expect(notices.single.canOpen, isFalse);
      expect(LostItemInbox.I.contains('ride-1'), isTrue);
    });

    test(
      'foreground shows a dismissible notice without Open and does not navigate',
      () {
        NotificationRouter.handle(_push('LOST_ITEM', id: 'fcm-2'));
        expect(opened, isEmpty);
        expect(notices.single.canOpen, isFalse);
        expect(notices.single.message, contains('open it after your ride'));
        expect(LostItemInbox.I.contains('ride-1'), isTrue);
      },
    );

    test('a tap in the bell mid-ride does not navigate', () {
      NotificationRouter.openFromData(_push('LOST_ITEM').data);
      expect(opened, isEmpty);
      expect(notices.single.canOpen, isFalse);
    });

    test('once the ride is over the parked chat can be opened', () {
      NotificationRouter.handle(_push('LOST_ITEM'), opened: true);
      expect(opened, isEmpty);

      busy = false;
      expect(LostItemInbox.I.alerts.single.rideId, 'ride-1');
      LostItemPush.requestOpen('ride-1'); // the banner's Open
      expect(opened, ['ride-1']);
      expect(LostItemInbox.I.contains('ride-1'), isFalse);
    });

    test(
      'Open pressed after a NEW ride started re-checks and does not navigate',
      () {
        busy = false;
        NotificationRouter.handle(_push('LOST_ITEM', id: 'fcm-3'));
        final open = notices.single.onOpen!;
        busy = true; // a ride began while the notice was still up
        open();
        expect(opened, isEmpty);
        expect(notices.last.canOpen, isFalse);
      },
    );

    test('the default busy check honours the HomeScreen hook', () {
      LostItemPush.isBusy = originalBusy;
      LostItemPush.homeBusy = () => true;
      expect(LostItemPush.isBusy(), isTrue);
      LostItemPush.homeBusy = () => false;
      expect(LostItemPush.isBusy(), isFalse);
      LostItemPush.homeBusy = null;
      expect(LostItemPush.isBusy(), isFalse);
    });
  });

  group('LOST_ITEM_MESSAGE', () {
    test('refreshes the chat that is open: no notice, no navigation', () async {
      final repo = FakeLostItemRepo()..thread = makeCase(chatEnabled: false);
      final c = LostItemChatController(
        rideId: 'ride-1',
        repo: repo,
        realtime: FakeRealtime(),
        periodic: FakePoller().create,
        toast: (_, _) {},
        onIncomingMessage: () {},
      );
      await c.start();
      repo.thread = makeCase(
        chatEnabled: false,
        messages: [msg('m1', 'passenger', 'are you there?', minute: 1)],
      );

      final handled = NotificationRouter.handle(_push('LOST_ITEM_MESSAGE'));
      await pumpEventQueue();

      expect(handled, isTrue);
      expect(opened, isEmpty);
      expect(notices, isEmpty);
      expect(c.messages.map((m) => m.id), ['m1']);
      c.shutdown();
    });

    test(
      'with no chat open, foreground shows a notice; Open goes to the chat',
      () {
        NotificationRouter.handle(_push('LOST_ITEM_MESSAGE', id: 'fcm-9'));
        expect(opened, isEmpty);
        expect(notices.single.title, contains('New message'));
        expect(notices.single.canOpen, isTrue);
        expect(LostItemInbox.I.alerts.single.hasNewMessage, isTrue);

        notices.single.onOpen!();
        expect(opened, ['ride-1']);
      },
    );

    test('a tap opens the chat when idle', () {
      NotificationRouter.handle(_push('LOST_ITEM_MESSAGE'), opened: true);
      expect(opened, ['ride-1']);
    });

    test('mid-ride: notice without Open, parked, no navigation', () {
      busy = true;
      NotificationRouter.handle(_push('LOST_ITEM_MESSAGE'));
      NotificationRouter.handle(_push('LOST_ITEM_MESSAGE'), opened: true);
      expect(opened, isEmpty);
      expect(notices.every((n) => !n.canOpen), isTrue);
      expect(LostItemInbox.I.contains('ride-1'), isTrue);
    });
  });

  group('LOST_ITEM_RESOLVED', () {
    test('closes the chat that is open and clears the parked alert', () async {
      final repo = FakeLostItemRepo()..thread = makeCase(chatEnabled: false);
      final c = LostItemChatController(
        rideId: 'ride-1',
        repo: repo,
        realtime: FakeRealtime(),
        periodic: FakePoller().create,
        toast: (_, _) {},
        onIncomingMessage: () {},
      );
      await c.start();
      LostItemInbox.I.add('ride-1');

      final handled = NotificationRouter.handle(_push('LOST_ITEM_RESOLVED'));
      await pumpEventQueue();

      expect(handled, isTrue);
      expect(c.status.value, 'resolved');
      expect(c.canSend, isFalse);
      expect(LostItemInbox.I.contains('ride-1'), isFalse);
      expect(opened, isEmpty);
      expect(notices, isEmpty);
      c.shutdown();
    });

    test(
      'with nothing open it only clears the alert (quiet note, no navigation)',
      () {
        LostItemInbox.I.add('ride-1');
        NotificationRouter.handle(_push('LOST_ITEM_RESOLVED'));
        expect(LostItemInbox.I.contains('ride-1'), isFalse);
        expect(opened, isEmpty);
        expect(notices.single.canOpen, isFalse);
      },
    );

    test('mid-ride it is silent', () {
      busy = true;
      LostItemInbox.I.add('ride-1');
      NotificationRouter.handle(_push('LOST_ITEM_RESOLVED'));
      expect(LostItemInbox.I.contains('ride-1'), isFalse);
      expect(opened, isEmpty);
      expect(notices, isEmpty);
    });
  });

  group('dedupe', () {
    test('the same FCM message delivered twice shows one notice', () {
      NotificationRouter.handle(_push('LOST_ITEM', id: 'same'));
      NotificationRouter.handle(_push('LOST_ITEM', id: 'same'));
      expect(notices, hasLength(1));

      // Even a long time later: it is the same message.
      clock = clock.add(const Duration(minutes: 5));
      NotificationRouter.handle(_push('LOST_ITEM', id: 'same'));
      expect(notices, hasLength(1));
    });

    test(
      'distinct FCM ids each notify; pushes without an id are throttled per ride',
      () {
        NotificationRouter.handle(_push('LOST_ITEM_MESSAGE', id: 'a'));
        NotificationRouter.handle(_push('LOST_ITEM_MESSAGE', id: 'b'));
        NotificationRouter.handle(_push('LOST_ITEM_MESSAGE', id: 'c'));
        expect(
          notices.length,
          3,
          reason: 'distinct FCM ids are distinct pushes',
        );

        notices.clear();
        NotificationRouter.handle(_push('LOST_ITEM_MESSAGE'));
        NotificationRouter.handle(_push('LOST_ITEM_MESSAGE'));
        expect(notices, hasLength(1), reason: 'no id: throttled by ride');
        clock = clock.add(const Duration(seconds: 20));
        NotificationRouter.handle(_push('LOST_ITEM_MESSAGE'));
        expect(notices, hasLength(2));
      },
    );

    test('different rides do not suppress each other', () {
      NotificationRouter.handle(_push('LOST_ITEM'));
      NotificationRouter.handle(_push('LOST_ITEM', ride: 'ride-2'));
      expect(notices.map((n) => n.rideId), ['ride-1', 'ride-2']);
    });
  });

  group('inbox', () {
    test(
      'one entry per ride, newest first; a message flags it and stays flagged',
      () {
        final inbox = LostItemInbox.I;
        inbox.add('r1', caseId: 'c1', at: t0);
        inbox.add('r2', caseId: 'c2', at: t0);
        expect(inbox.alerts.map((a) => a.rideId), ['r2', 'r1']);

        inbox.add('r1', hasNewMessage: true, at: t0);
        expect(inbox.alerts.map((a) => a.rideId), ['r1', 'r2']);
        expect(inbox.alerts.first.hasNewMessage, isTrue);
        expect(inbox.alerts.first.caseId, 'c1', reason: 'case id survives');

        inbox.add('r1', at: t0);
        expect(inbox.alerts.first.hasNewMessage, isTrue);

        inbox.remove('r1');
        expect(inbox.alerts.map((a) => a.rideId), ['r2']);
        inbox.clear();
        expect(inbox.alerts, isEmpty);
      },
    );

    test('an empty ride id is ignored', () {
      LostItemInbox.I.add('');
      expect(LostItemInbox.I.alerts, isEmpty);
    });
  });
}
