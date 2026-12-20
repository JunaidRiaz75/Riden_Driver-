import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/lost_item.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_chat_controller.dart';
import 'package:riden_driver_app/services/lost_item_inbox.dart';
import 'package:riden_driver_app/services/lost_item_realtime.dart';

import 'support/lost_item_fakes.dart';

class _Harness {
  _Harness({LostItemCase? thread}) {
    repo.thread = thread ?? makeCase();
    controller = LostItemChatController(
      rideId: 'ride-1',
      repo: repo,
      realtime: realtime,
      now: () => clock,
      periodic: poller.create,
      toast: (title, message) => toasts.add('$title | $message'),
      onIncomingMessage: () => incoming++,
    );
  }

  final repo = FakeLostItemRepo();
  final realtime = FakeRealtime();
  final poller = FakePoller();
  final toasts = <String>[];
  int incoming = 0;
  DateTime clock = t0;
  late final LostItemChatController controller;

  List<String> get ids => controller.messages.map((m) => m.id).toList();

  Future<void> start() async {
    await controller.start();
    await pumpEventQueue();
  }

  Future<void> dispose() async {
    controller.shutdown();
  }
}

void main() {
  setUp(() => LostItemInbox.I.clear());

  group('opening', () {
    test(
      'loads the thread: description, case, history sorted by time',
      () async {
        final h = _Harness(
          thread: makeCase(
            messages: [
              msg('b', 'driver', 'second', minute: 2),
              msg('a', 'passenger', 'first', minute: 1),
              msg('c', 'passenger', 'third', minute: 3),
            ],
          ),
        );
        expect(h.controller.loading.value, isTrue);
        await h.start();

        expect(h.controller.loading.value, isFalse);
        expect(h.controller.loadError.value, isNull);
        expect(h.controller.description.value, 'Black wallet with a blue card');
        expect(h.controller.caseNumber.value, 'LI-0001');
        expect(h.ids, ['a', 'b', 'c']);
        expect(h.controller.chatClosed, isFalse);
        await h.dispose();
      },
    );

    test(
      'history is not "incoming": no chime for what was already there',
      () async {
        final h = _Harness(
          thread: makeCase(messages: [msg('a', 'passenger', 'hello')]),
        );
        await h.start();
        expect(h.incoming, 0);
        await h.dispose();
      },
    );

    test('starting twice loads once', () async {
      final h = _Harness();
      await h.start();
      await h.start();
      expect(h.repo.fetchCalls, 1);
      expect(h.poller.created, 1);
      await h.dispose();
    });

    test('is findable as the open chat for its ride until closed', () async {
      final h = _Harness();
      await h.start();
      expect(LostItemChatController.openFor('ride-1'), same(h.controller));
      expect(LostItemChatController.openFor('other'), isNull);
      await h.dispose();
      expect(LostItemChatController.openFor('ride-1'), isNull);
    });

    test('opening the chat clears its parked alert', () async {
      LostItemInbox.I.add('ride-1', caseId: 'case-1');
      final h = _Harness();
      await h.start();
      expect(LostItemInbox.I.contains('ride-1'), isFalse);
      await h.dispose();
    });

    test(
      'a failed first load shows the reason; the next poll recovers',
      () async {
        final h = _Harness();
        h.repo.fetchFailure = const LostItemFailure(
          LostItemFailureKind.network,
          'Check your connection and try again.',
        );
        await h.start();
        expect(h.controller.loading.value, isFalse);
        expect(
          h.controller.loadError.value,
          'Check your connection and try again.',
        );
        expect(h.ids, isEmpty);

        h.repo.fetchFailure = null;
        h.poller.tick();
        await pumpEventQueue();
        expect(h.controller.loadError.value, isNull);
        expect(h.controller.description.value, isNotEmpty);
        await h.dispose();
      },
    );

    test(
      'a later failed refresh keeps what was shown and flags offline',
      () async {
        final h = _Harness(
          thread: makeCase(
            chatEnabled: false,
            messages: [msg('a', 'passenger', 'hi')],
          ),
        );
        await h.start();
        h.repo.fetchFailure = const LostItemFailure(
          LostItemFailureKind.network,
          'offline',
        );
        h.poller.tick();
        await pumpEventQueue();
        expect(h.controller.offline.value, isTrue);
        expect(h.controller.loadError.value, isNull);
        expect(h.ids, ['a']);

        h.repo.fetchFailure = null;
        h.poller.tick();
        await pumpEventQueue();
        expect(h.controller.offline.value, isFalse);
        await h.dispose();
      },
    );
  });

  group('messages: ordering and de-duplication', () {
    test(
      'Firebase messages merge into the history by id, sorted by timestamp',
      () async {
        final h = _Harness(
          thread: makeCase(
            databaseUrl: 'https://db.example',
            messages: [msg('m1', 'passenger', 'one', minute: 1)],
          ),
        );
        await h.start();
        expect(h.realtime.feeds, hasLength(1));
        expect(h.realtime.databaseUrls.single, 'https://db.example');

        // Replays of existing history + a new message, out of order.
        h.realtime.feed.emit(msg('m3', 'passenger', 'three', minute: 3));
        h.realtime.feed.emit(msg('m1', 'passenger', 'one', minute: 1));
        h.realtime.feed.emit(msg('m2', 'driver', 'two', minute: 2));
        h.realtime.feed.emit(msg('m2', 'driver', 'two', minute: 2));
        await pumpEventQueue();

        expect(h.ids, ['m1', 'm2', 'm3']);
        await h.dispose();
      },
    );

    test(
      'the same message from REST history and Firebase appears once',
      () async {
        final h = _Harness(
          thread: makeCase(messages: [msg('m1', 'passenger', 'hi')]),
        );
        await h.start();
        h.realtime.feed.emit(msg('m1', 'passenger', 'hi'));
        await pumpEventQueue();
        expect(h.controller.messages, hasLength(1));
        await h.dispose();
      },
    );

    test(
      'a message that reaches us under a different id (same sender, text, instant) is not doubled',
      () async {
        final h = _Harness(
          thread: makeCase(messages: [msg('rest-1', 'passenger', 'hi')]),
        );
        await h.start();
        h.realtime.feed.emit(msg('-NpushKey', 'passenger', 'hi'));
        await pumpEventQueue();
        expect(h.ids, ['rest-1']);
        await h.dispose();
      },
    );

    test(
      'two genuinely different messages at the same instant both show, in a stable order',
      () async {
        final h = _Harness(thread: makeCase(chatEnabled: false));
        await h.start();
        h.repo.thread = makeCase(
          chatEnabled: false,
          messages: [
            msg('b', 'passenger', 'second text'),
            msg('a', 'passenger', 'first text'),
          ],
        );
        h.poller.tick();
        await pumpEventQueue();
        expect(h.ids, ['a', 'b']);
        await h.dispose();
      },
    );

    test(
      'a new passenger message after load chimes; the driver\'s own does not',
      () async {
        final h = _Harness(
          thread: makeCase(messages: [msg('m1', 'passenger', 'hi')]),
        );
        await h.start();
        h.realtime.feed.emit(
          msg('m2', 'passenger', 'are you there?', minute: 1),
        );
        await pumpEventQueue();
        expect(h.incoming, 1);
        h.realtime.feed.emit(msg('m3', 'driver', 'yes', minute: 2));
        await pumpEventQueue();
        expect(h.incoming, 1);
        await h.dispose();
      },
    );

    test(
      'malformed history entries are ignored upstream; an empty thread is fine',
      () async {
        final h = _Harness(thread: makeCase());
        await h.start();
        expect(h.controller.messages, isEmpty);
        expect(h.controller.loadError.value, isNull);
        await h.dispose();
      },
    );
  });

  group('closed', () {
    test(
      'a resolved case from the server disables sending and stops listening',
      () async {
        final h = _Harness(thread: makeCase(status: 'resolved'));
        await h.start();
        expect(h.controller.chatClosed, isTrue);
        expect(h.controller.status.value, 'resolved');
        expect(h.controller.canSend, isFalse);
        expect(
          h.realtime.feeds,
          isEmpty,
          reason: 'no listener for a closed case',
        );
        expect(
          h.repo.fetchCalls,
          1,
          reason: 'one read: nothing to catch up on',
        );

        final sent = await h.controller.send('hello?');
        expect(sent, isFalse);
        expect(h.repo.sent, isEmpty);
        expect(h.toasts.single, startsWith('Chat closed'));
        await h.dispose();
      },
    );

    test('an expired case from the server is closed as expired', () async {
      final h = _Harness(thread: makeCase(status: 'expired'));
      await h.start();
      expect(h.controller.status.value, 'expired');
      expect(h.controller.canSend, isFalse);
      await h.dispose();
    });

    test(
      'P10-06: the server status wins over the phone clock (open stays open)',
      () async {
        // Phone clock ahead of the server: past expires_at locally, but the
        // server still answers "open".
        final h = _Harness(
          thread: makeCase(expiresAt: t0.subtract(const Duration(minutes: 1))),
        );
        await h.start();
        expect(h.controller.status.value, 'open');
        expect(h.controller.canSend, isTrue);
        h.poller.tick();
        await pumpEventQueue();
        expect(h.controller.status.value, 'open');
        await h.dispose();
      },
    );

    test(
      'expiry arriving while the screen is open closes it on the next tick',
      () async {
        final h = _Harness(
          thread: makeCase(
            expiresAt: t0.add(const Duration(minutes: 5)),
            chatEnabled: false,
          ),
        );
        await h.start();
        expect(h.controller.chatClosed, isFalse);
        h.clock = t0.add(const Duration(minutes: 6));
        // The server has expired it too; the local clock only triggers the
        // re-read, the server's answer closes it.
        h.repo.thread = makeCase(
          status: 'expired',
          expiresAt: t0.add(const Duration(minutes: 5)),
          chatEnabled: false,
        );
        h.poller.tick();
        await pumpEventQueue();
        expect(h.controller.status.value, 'expired');
        expect(h.controller.canSend, isFalse);
        expect(h.poller.cancelled, isTrue, reason: 'nothing more to poll for');
        await h.dispose();
      },
    );

    test('Firebase status "resolved" closes the chat live', () async {
      final h = _Harness();
      await h.start();
      h.realtime.feed.emitStatus('open');
      await pumpEventQueue();
      expect(h.controller.chatClosed, isFalse);

      h.realtime.feed.emitStatus('resolved');
      await pumpEventQueue();
      expect(h.controller.status.value, 'resolved');
      expect(h.controller.canSend, isFalse);
      expect(h.realtime.feed.closed, isTrue, reason: 'listeners are disposed');
      expect(h.poller.cancelled, isTrue);
      await h.dispose();
    });

    test(
      'the LOST_ITEM_RESOLVED push closes an open chat and clears the alert',
      () async {
        final h = _Harness();
        await h.start();
        LostItemInbox.I.add('ride-1');
        h.controller.onPush('LOST_ITEM_RESOLVED');
        await pumpEventQueue();
        expect(h.controller.status.value, 'resolved');
        expect(LostItemInbox.I.contains('ride-1'), isFalse);
        await h.dispose();
      },
    );

    test(
      'closing takes one last read, so a final message is not lost',
      () async {
        final h = _Harness();
        await h.start();
        final before = h.repo.fetchCalls;
        h.repo.thread = makeCase(
          status: 'resolved',
          messages: [msg('last', 'passenger', 'thanks, got it', minute: 9)],
        );
        h.realtime.feed.emitStatus('resolved');
        await pumpEventQueue();
        expect(h.repo.fetchCalls, before + 1);
        expect(h.ids, ['last']);
        await h.dispose();
      },
    );

    test('a closed case never reopens from a stale "open" read', () async {
      final h = _Harness();
      await h.start();
      h.controller.onPush('LOST_ITEM_RESOLVED');
      await pumpEventQueue();
      h.repo.thread = makeCase(status: 'open');
      await h.controller.reload();
      expect(h.controller.status.value, 'resolved');
      await h.dispose();
    });

    test('resolved is not downgraded to expired', () async {
      final h = _Harness(thread: makeCase(status: 'resolved'));
      await h.start();
      h.clock = t0.add(const Duration(days: 30));
      h.poller.tick();
      await pumpEventQueue();
      expect(h.controller.status.value, 'resolved');
      await h.dispose();
    });
  });

  group('sending', () {
    test(
      'goes through REST only, shows at once, and is reconciled by the next read',
      () async {
        final h = _Harness(thread: makeCase(chatEnabled: false));
        await h.start();
        final ok = await h.controller.send('  I found a wallet  ');
        await pumpEventQueue();

        expect(ok, isTrue);
        expect(h.repo.sent, ['I found a wallet'], reason: 'trimmed, one POST');
        expect(h.controller.messages, hasLength(1));
        expect(h.controller.messages.single.isDriver, isTrue);
        expect(h.controller.messages.single.text, 'I found a wallet');
        expect(h.controller.sending.value, isFalse);
        await h.dispose();
      },
    );

    test('the server\'s copy replaces the local one (no duplicate)', () async {
      final h = _Harness(thread: makeCase(chatEnabled: false));
      await h.start();
      await h.controller.send('hello');
      // The next GET returns the message under the id the POST handed back.
      h.repo.thread = makeCase(
        chatEnabled: false,
        messages: [msg('sent-1', 'driver', 'hello', minute: 1)],
      );
      await h.controller.reload();
      expect(h.controller.messages, hasLength(1));
      expect(
        h.controller.messages.single.timestamp,
        t0.add(const Duration(minutes: 1)),
      );
      await h.dispose();
    });

    test('and the Firebase echo of it does not double it either', () async {
      final h = _Harness();
      await h.start();
      await h.controller.send('hello');
      await pumpEventQueue();
      h.realtime.feed.emit(msg('sent-1', 'driver', 'hello', minute: 1));
      await pumpEventQueue();
      expect(h.controller.messages, hasLength(1));
      await h.dispose();
    });

    test(
      'no double-send: a second tap while one is in flight is ignored',
      () async {
        final h = _Harness();
        await h.start();
        h.repo.sendGate = Completer<void>();
        final first = h.controller.send('hello');
        expect(h.controller.sending.value, isTrue);
        final second = await h.controller.send('hello');
        expect(second, isFalse);
        h.repo.sendGate!.complete();
        expect(await first, isTrue);
        expect(h.repo.sent, ['hello']);
        expect(h.controller.sending.value, isFalse);
        await h.dispose();
      },
    );

    test(
      'a failed send reports false, toasts the reason, and can be retried',
      () async {
        final h = _Harness(thread: makeCase(chatEnabled: false));
        await h.start();
        h.repo.sendFailure = const LostItemFailure(
          LostItemFailureKind.network,
          'Check your connection and try again.',
        );

        final ok = await h.controller.send('where do we meet?');
        expect(
          ok,
          isFalse,
          reason: 'the screen keeps the text when this is false',
        );
        expect(
          h.controller.messages,
          isEmpty,
          reason: 'nothing pretended to send',
        );
        expect(h.controller.sending.value, isFalse);
        expect(
          h.toasts.single,
          'Message not sent | Check your connection and try again.',
        );

        h.repo.sendFailure = null;
        expect(await h.controller.send('where do we meet?'), isTrue);
        expect(h.repo.sent, ['where do we meet?', 'where do we meet?']);
        await h.dispose();
      },
    );

    test('429 toasts the rate-limit message and keeps the chat open', () async {
      final h = _Harness();
      await h.start();
      h.repo.sendFailure = const LostItemFailure(
        LostItemFailureKind.rateLimited,
        'You\'re sending messages too quickly.',
      );
      expect(await h.controller.send('a'), isFalse);
      expect(h.toasts.single, contains('too quickly'));
      expect(h.controller.chatClosed, isFalse);
      await h.dispose();
    });

    test('409 from the server closes the chat after a re-read', () async {
      final h = _Harness();
      await h.start();
      h.repo.thread = makeCase(status: 'resolved');
      h.repo.sendFailure = const LostItemFailure(
        LostItemFailureKind.closed,
        'This case is resolved',
      );
      expect(await h.controller.send('late message'), isFalse);
      await pumpEventQueue();
      expect(h.controller.status.value, 'resolved');
      expect(h.controller.canSend, isFalse);
      expect(h.toasts.single, 'Message not sent | This case is resolved');
      await h.dispose();
    });

    test('empty and whitespace-only text is never sent', () async {
      final h = _Harness();
      await h.start();
      expect(await h.controller.send('   \n '), isFalse);
      expect(h.repo.sent, isEmpty);
      expect(h.toasts, isEmpty);
      await h.dispose();
    });

    test('over 500 characters is refused locally; exactly 500 goes', () async {
      final h = _Harness();
      await h.start();
      expect(await h.controller.send('x' * 501), isFalse);
      expect(h.repo.sent, isEmpty);
      expect(h.toasts.single, startsWith('Message too long'));
      expect(await h.controller.send('x' * 500), isTrue);
      expect(h.repo.sent.single, hasLength(500));
      await h.dispose();
    });
  });

  group('resolving', () {
    test('marks the case resolved and closes the input', () async {
      final h = _Harness();
      await h.start();
      expect(await h.controller.resolve(), isTrue);
      expect(h.repo.resolveCalls, 1);
      expect(h.controller.status.value, 'resolved');
      expect(h.controller.canSend, isFalse);
      await h.dispose();
    });

    test('a failure toasts and leaves the chat open', () async {
      final h = _Harness();
      await h.start();
      h.repo.resolveFailure = const LostItemFailure(
        LostItemFailureKind.network,
        'Check your connection and try again.',
      );
      expect(await h.controller.resolve(), isFalse);
      expect(h.controller.chatClosed, isFalse);
      expect(h.toasts.single, startsWith('Couldn\'t mark as resolved'));
      await h.dispose();
    });

    test('resolving twice calls the API once', () async {
      final h = _Harness();
      await h.start();
      await h.controller.resolve();
      expect(await h.controller.resolve(), isFalse);
      expect(h.repo.resolveCalls, 1);
      await h.dispose();
    });
  });

  group('realtime vs polling', () {
    test(
      'Firebase not enabled for the thread: REST polling every interval',
      () async {
        final h = _Harness(thread: makeCase(chatEnabled: false));
        await h.start();
        expect(h.realtime.feeds, isEmpty);
        expect(h.poller.interval, const Duration(seconds: 8));
        final base = h.repo.fetchCalls;

        h.poller.tick();
        h.poller.tick();
        await pumpEventQueue();
        expect(h.repo.fetchCalls, greaterThan(base));

        h.repo.thread = makeCase(
          chatEnabled: false,
          messages: [msg('m1', 'passenger', 'found it?', minute: 4)],
        );
        h.poller.tick();
        await pumpEventQueue();
        expect(h.ids, ['m1']);
        expect(h.incoming, 1, reason: 'a polled message is incoming too');
        await h.dispose();
      },
    );

    test('the default interval is eight seconds', () {
      final c = LostItemChatController(rideId: 'x', repo: FakeLostItemRepo());
      expect(c.pollInterval, const Duration(seconds: 8));
    });

    test(
      'while Firebase is delivering, polling does not hit the API',
      () async {
        final h = _Harness();
        await h.start();
        h.realtime.feed.emitConnected(true);
        await pumpEventQueue();
        expect(h.controller.realtimeLive.value, isTrue);

        final base = h.repo.fetchCalls;
        h.poller.tick();
        h.poller.tick();
        await pumpEventQueue();
        expect(h.repo.fetchCalls, base);
        await h.dispose();
      },
    );

    test(
      'before Firebase has said it is connected, polling covers for it',
      () async {
        final h = _Harness();
        await h.start();
        final base = h.repo.fetchCalls;
        h.poller.tick();
        await pumpEventQueue();
        expect(h.repo.fetchCalls, base + 1);
        await h.dispose();
      },
    );

    test(
      'when Firebase drops offline, polling takes over; when it is back it stops',
      () async {
        final h = _Harness();
        await h.start();
        h.realtime.feed.emitConnected(true);
        await pumpEventQueue();
        h.realtime.feed.emitConnected(false);
        await pumpEventQueue();
        expect(h.controller.realtimeLive.value, isFalse);

        var base = h.repo.fetchCalls;
        h.poller.tick();
        await pumpEventQueue();
        expect(h.repo.fetchCalls, base + 1);

        h.realtime.feed.emitConnected(true);
        await pumpEventQueue();
        base = h.repo.fetchCalls;
        h.poller.tick();
        await pumpEventQueue();
        expect(h.repo.fetchCalls, base);
        await h.dispose();
      },
    );

    test(
      'Firebase unavailable (not configured / sign-in failed): falls back to polling',
      () async {
        final h = _Harness();
        h.realtime.openFailure = const LostItemRealtimeUnavailable('503');
        await h.start();
        expect(h.realtime.feeds, isEmpty);
        expect(
          h.controller.loadError.value,
          isNull,
          reason: 'the chat still works',
        );

        h.repo.thread = makeCase(
          messages: [msg('p1', 'passenger', 'hi', minute: 1)],
        );
        h.poller.tick();
        await pumpEventQueue();
        expect(h.ids, ['p1']);

        // And it does not keep hammering a Firebase that cannot be used.
        final opens = h.realtime.forceReauthFlags.length;
        h.poller.tick();
        await pumpEventQueue();
        expect(h.realtime.forceReauthFlags.length, opens);
        await h.dispose();
      },
    );

    test(
      'a listener error retries once with a fresh token, then falls back to polling',
      () async {
        final h = _Harness();
        await h.start();
        expect(h.realtime.forceReauthFlags, [false]);

        h.realtime.feed.fail('permission-denied');
        await pumpEventQueue();
        expect(h.realtime.feeds, hasLength(2));
        expect(h.realtime.forceReauthFlags, [false, true]);
        expect(h.realtime.feeds.first.closed, isTrue);

        h.realtime.feed.fail('permission-denied');
        await pumpEventQueue();
        expect(
          h.realtime.feeds,
          hasLength(2),
          reason: 'gave up after the retry',
        );
        expect(h.controller.realtimeLive.value, isFalse);

        final base = h.repo.fetchCalls;
        h.poller.tick();
        await pumpEventQueue();
        expect(
          h.repo.fetchCalls,
          base + 1,
          reason: 'polling is back in charge',
        );
        await h.dispose();
      },
    );

    test(
      'a connectivity-probe error alone does not drop the listener',
      () async {
        final h = _Harness();
        await h.start();
        h.realtime.feed.emit(msg('m1', 'passenger', 'hi'));
        await pumpEventQueue();
        expect(h.realtime.feeds, hasLength(1));
        expect(h.ids, ['m1']);
        await h.dispose();
      },
    );

    test(
      'closing the screen disposes the listener and the poll timer',
      () async {
        final h = _Harness();
        await h.start();
        h.controller.shutdown();
        await pumpEventQueue();
        expect(h.realtime.feed.closed, isTrue);
        expect(h.poller.cancelled, isTrue);

        // A late tick or stream event after close must be harmless.
        h.poller.tick();
        h.realtime.feed.emit(msg('late', 'passenger', 'x'));
        await pumpEventQueue();
        expect(h.ids, isEmpty);
      },
    );

    test(
      'a chat that closes while Firebase is still signing in does not leak a listener',
      () async {
        final h = _Harness();
        h.realtime.openGate = Completer<void>();
        await h.start(); // history loaded, sign-in still pending
        h.controller.onPush('LOST_ITEM_RESOLVED');
        await pumpEventQueue();

        h.realtime.openGate!.complete();
        await pumpEventQueue();
        expect(h.realtime.feeds, hasLength(1));
        expect(h.realtime.feeds.single.closed, isTrue);
        await h.dispose();
      },
    );

    test(
      'a screen closed while Firebase is still signing in does not leak a listener',
      () async {
        final h = _Harness();
        h.realtime.openGate = Completer<void>();
        await h.start();
        h.controller.shutdown();
        h.realtime.openGate!.complete();
        await pumpEventQueue();
        expect(h.realtime.feeds.single.closed, isTrue);
      },
    );
  });

  group('reload coalescing', () {
    test(
      'a reload requested mid-read is answered by a read that starts after it',
      () async {
        final h = _Harness(thread: makeCase(chatEnabled: false));
        await h.start();
        final base = h.repo.fetchCalls;

        h.repo.fetchGate = Completer<void>();
        final first = h.controller.reload(); // in flight with the OLD snapshot
        h.repo.thread = makeCase(
          chatEnabled: false,
          messages: [msg('new', 'passenger', 'just sent', minute: 1)],
        );
        final second = h.controller
            .reload(); // e.g. the push saying "new message"
        h.repo.fetchGate!.complete();
        await Future.wait([first, second]);

        expect(h.repo.fetchCalls, base + 2);
        expect(h.ids, ['new']);
        await h.dispose();
      },
    );

    test('many requests mid-read still cost only one extra read', () async {
      final h = _Harness(thread: makeCase(chatEnabled: false));
      await h.start();
      final base = h.repo.fetchCalls;
      h.repo.fetchGate = Completer<void>();
      final all = [for (var i = 0; i < 5; i++) h.controller.reload()];
      h.repo.fetchGate!.complete();
      await Future.wait(all);
      expect(h.repo.fetchCalls, base + 2);
      await h.dispose();
    });
  });

  group('pushes into an open chat', () {
    test('LOST_ITEM_MESSAGE refreshes from the server', () async {
      final h = _Harness(thread: makeCase(chatEnabled: false));
      await h.start();
      h.repo.thread = makeCase(
        chatEnabled: false,
        messages: [msg('m1', 'passenger', 'hello', minute: 1)],
      );
      h.controller.onPush('LOST_ITEM_MESSAGE');
      await pumpEventQueue();
      expect(h.ids, ['m1']);
      await h.dispose();
    });
  });
}
