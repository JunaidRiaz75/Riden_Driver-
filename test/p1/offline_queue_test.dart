// Phase 1 item 2: the connection monitor, the offline action queue and the
// replayer. Taps made offline are saved and replayed IN ORDER on reconnect;
// replay is idempotent (a step the server already took is skipped, a ride is
// never completed twice).

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/ride_action_replayer.dart';

import '../support/fake_timers.dart';

void main() {
  group('ConnectionMonitor', () {
    late FakeTimers timers;
    late bool reachable;
    late int probes;
    late ConnectionMonitor m;

    setUp(() {
      timers = FakeTimers();
      reachable = true;
      probes = 0;
      m = ConnectionMonitor(
        changes: const Stream.empty(),
        current: () async => [ConnectivityResult.wifi],
        probe: () async {
          probes++;
          return reachable;
        },
        timer: timers.create,
      );
    });
    tearDown(() => m.dispose());

    test('no transport at all is offline without asking the server', () async {
      await m.onTransport([ConnectivityResult.none]);
      expect(m.isOffline, isTrue);
      expect(probes, 0);
    });

    test(
      'web treats a missing OS transport as an API reachability check',
      () async {
        final webMonitor = ConnectionMonitor(
          isWeb: true,
          probe: () async {
            probes++;
            return true;
          },
          timer: timers.create,
        );
        await webMonitor.onTransport([ConnectivityResult.none]);
        expect(webMonitor.isOffline, isFalse);
        expect(probes, 1);
        webMonitor.dispose();
      },
    );

    test('a transport with an unreachable server is still offline', () async {
      reachable = false;
      await m.onTransport([ConnectivityResult.wifi]);
      expect(m.isOffline, isTrue);
      expect(probes, 1);
    });

    test('wifi that really reaches the server is online', () async {
      await m.onTransport([ConnectivityResult.wifi]);
      expect(m.state, LinkState.online);
    });

    test('while offline it probes again on a timer and comes back', () async {
      reachable = false;
      await m.onTransport([ConnectivityResult.wifi]);
      var flips = 0;
      m.addListener(() => flips++);
      reachable = true;
      timers.fireFirst();
      await pumpEventQueue();
      expect(m.isOffline, isFalse);
      expect(flips, 1);
    });

    test('listeners are told only when the state changes', () async {
      var flips = 0;
      m.addListener(() => flips++);
      await m.onTransport([ConnectivityResult.wifi]);
      await m.onTransport([ConnectivityResult.mobile]);
      expect(flips, 0);
      await m.onTransport([ConnectivityResult.none]);
      await m.onTransport([ConnectivityResult.none]);
      expect(flips, 1);
    });

    test('a failed request makes it check the server now', () async {
      reachable = false;
      await m.reportFailure();
      expect(m.isOffline, isTrue);
      reachable = true;
      await m.reportFailure();
      expect(m.isOffline, isFalse);
    });

    test('a probe that throws counts as unreachable', () async {
      final bad = ConnectionMonitor(
        probe: () async => throw Exception('boom'),
        timer: timers.create,
      );
      await bad.reportFailure();
      expect(bad.isOffline, isTrue);
      bad.dispose();
    });
  });

  group('OfflineActionQueue', () {
    late FakeTimers timers;
    late FakeClock clock;
    late MemoryOfflineQueueStore store;
    late ConnectionMonitor monitor;
    late OfflineActionQueue q;
    late List<String> sent;
    late Map<String, ReplayOutcome> script;

    ReplayOutcome Function(QueuedItem)? override;
    var qDisposed = false;

    setUp(() async {
      timers = FakeTimers();
      clock = FakeClock();
      store = MemoryOfflineQueueStore();
      monitor = ConnectionMonitor(
        changes: const Stream.empty(),
        current: () async => [ConnectivityResult.wifi],
        probe: () async => true,
        timer: timers.create,
      );
      sent = [];
      script = {};
      override = null;
      qDisposed = false;
      q =
          OfflineActionQueue(
              store: store,
              monitor: monitor,
              timer: timers.create,
              now: clock.call,
              maxLocations: 5,
            )
            ..replayer = (item) async {
              final o =
                  override?.call(item) ??
                  script['${item.kind.name}:${item.rideId}'] ??
                  ReplayOutcome.sent;
              if (o == ReplayOutcome.sent) {
                sent.add('${item.kind.name}:${item.rideId}');
              }
              return o;
            };
      await q.init();
    });
    tearDown(() {
      if (!qDisposed) q.dispose();
      monitor.dispose();
    });

    Future<void> goOffline() => monitor.onTransport([ConnectivityResult.none]);
    Future<void> goOnline() async {
      await monitor.onTransport([ConnectivityResult.wifi]);
      await pumpEventQueue();
    }

    test('taps made offline replay in the order they were made', () async {
      await goOffline();
      q.enqueueAction(QueuedKind.arrive, 'r1');
      q.enqueueLocation('r1', 49.1, -123.1, 90);
      q.enqueueAction(QueuedKind.start, 'r1');
      q.enqueueLocation('r1', 49.2, -123.2, null);
      q.enqueueAction(QueuedKind.complete, 'r1');
      expect(sent, isEmpty, reason: 'nothing is sent while offline');
      expect(q.actions.map((i) => i.kind), [
        QueuedKind.arrive,
        QueuedKind.start,
        QueuedKind.complete,
      ]);

      await goOnline();
      expect(sent, [
        'arrive:r1',
        'location:r1',
        'start:r1',
        'location:r1',
        'complete:r1',
      ]);
      expect(q.isEmpty, isTrue);
      expect(q.lastSentCount, 3, reason: 'taps, not location posts');
    });

    test('a repeated tap of the same step is saved once', () async {
      await goOffline();
      expect(q.enqueueAction(QueuedKind.arrive, 'r1'), isTrue);
      expect(q.enqueueAction(QueuedKind.arrive, 'r1'), isFalse);
      expect(q.enqueueAction(QueuedKind.arrive, 'r2'), isTrue);
      expect(q.actions.length, 2);
    });

    test(
      'skipped steps are not sent but the rest still are (idempotent)',
      () async {
        await goOffline();
        q
          ..enqueueAction(QueuedKind.arrive, 'r1')
          ..enqueueAction(QueuedKind.start, 'r1');
        script['arrive:r1'] = ReplayOutcome.alreadyAdvanced;
        await goOnline();
        expect(sent, ['start:r1']);
        expect(q.isEmpty, isTrue);
        expect(q.lastSentCount, 1);
      },
    );

    test(
      'a still-failing network stops the replay and keeps the rest',
      () async {
        await goOffline();
        q
          ..enqueueAction(QueuedKind.arrive, 'r1')
          ..enqueueAction(QueuedKind.start, 'r1');
        script['start:r1'] = ReplayOutcome.retryLater;
        await goOnline();
        expect(sent, ['arrive:r1']);
        expect(q.actions.map((i) => i.kind), [QueuedKind.start]);
        expect(timers.active, isNotEmpty, reason: 'a retry is scheduled');

        script.remove('start:r1');
        timers.fireLast();
        await pumpEventQueue();
        expect(sent, ['arrive:r1', 'start:r1']);
        expect(q.isEmpty, isTrue);
      },
    );

    test(
      'a ride that ended drops every later step for that ride only',
      () async {
        await goOffline();
        q
          ..enqueueAction(QueuedKind.arrive, 'r1')
          ..enqueueAction(QueuedKind.start, 'r1')
          ..enqueueAction(QueuedKind.arrive, 'r2');
        script['arrive:r1'] = ReplayOutcome.rideEnded;
        await goOnline();
        expect(sent, ['arrive:r2']);
        expect(q.isEmpty, isTrue);
      },
    );

    test(
      'a start that needs the PIN tells the driver and drops that ride',
      () async {
        String? notice;
        q.onNotice = (m) => notice = m;
        await goOffline();
        q
          ..enqueueAction(QueuedKind.start, 'r1')
          ..enqueueAction(QueuedKind.complete, 'r1');
        script['start:r1'] = ReplayOutcome.needsDriver;
        await goOnline();
        expect(sent, isEmpty);
        expect(q.isEmpty, isTrue);
        expect(notice, contains('PIN'));
      },
    );

    test('a refused item is dropped and the replay carries on', () async {
      await goOffline();
      q
        ..enqueueLocation('r1', 1, 2, null)
        ..enqueueAction(QueuedKind.arrive, 'r1');
      override = (i) => i.kind == QueuedKind.location
          ? ReplayOutcome.rejected
          : ReplayOutcome.sent;
      await goOnline();
      expect(sent, ['arrive:r1']);
      expect(q.isEmpty, isTrue);
    });

    test(
      'only the newest location posts are kept, taps never dropped',
      () async {
        await goOffline();
        q.enqueueAction(QueuedKind.arrive, 'r1');
        for (var i = 0; i < 9; i++) {
          q.enqueueLocation('r1', i.toDouble(), 0, null);
        }
        final locs = q.items
            .where((i) => i.kind == QueuedKind.location)
            .toList();
        expect(locs.length, 5);
        expect(locs.first.data['lat'], 4.0, reason: 'oldest four were dropped');
        expect(q.actions.length, 1);
      },
    );

    test('saved items survive a restart and replay afterwards', () async {
      await goOffline();
      q
        ..enqueueAction(QueuedKind.arrive, 'r1')
        ..enqueueAction(QueuedKind.start, 'r1');
      await pumpEventQueue();
      expect(store.items.length, 2);
      q.dispose(); // the app dies here
      qDisposed = true;

      final again =
          OfflineActionQueue(
              store: store,
              monitor: monitor,
              timer: timers.create,
              now: clock.call,
            )
            ..replayer = (item) async {
              sent.add('${item.kind.name}:${item.rideId}');
              return ReplayOutcome.sent;
            };
      await again.init();
      await goOnline();
      expect(sent, ['arrive:r1', 'start:r1']);
      expect(again.isEmpty, isTrue);
      expect(store.items, isEmpty);
      again.dispose();
    });

    test('enqueue order continues after a restart (no seq clash)', () async {
      store.items = [
        QueuedItem(
          seq: 7,
          kind: QueuedKind.arrive,
          rideId: 'r1',
          at: clock.now,
        ).toJson(),
      ];
      await goOffline();
      final seeded = OfflineActionQueue(
        store: store,
        monitor: monitor,
        timer: timers.create,
        now: clock.call,
      );
      await seeded.init();
      seeded.enqueueAction(QueuedKind.start, 'r1');
      expect(seeded.items.map((i) => i.seq), [7, 8]);
      seeded.dispose();
    });

    test('a corrupt saved entry is ignored', () async {
      store.items = [
        {'kind': 'nonsense'},
        QueuedItem(
          seq: 1,
          kind: QueuedKind.start,
          rideId: 'r',
          at: clock.now,
        ).toJson(),
      ];
      await goOffline();
      final seeded = OfflineActionQueue(
        store: store,
        monitor: monitor,
        timer: timers.create,
        now: clock.call,
      );
      await seeded.init();
      expect(seeded.items.length, 1);
      seeded.dispose();
    });

    test('while a replay runs, only one replay runs', () async {
      await goOffline();
      q.enqueueAction(QueuedKind.arrive, 'r1');
      await goOnline();
      await Future.wait([q.flush(), q.flush()]);
      expect(sent, ['arrive:r1']);
    });

    test('clear() forgets everything (sign-out)', () async {
      await goOffline();
      q.enqueueAction(QueuedKind.arrive, 'r1');
      q.clear();
      expect(q.isEmpty, isTrue);
    });
  });

  group('rideStatusRank', () {
    test('orders the ride steps and flags ended rides', () {
      expect(rideStatusRank('driver_assigned'), 0);
      expect(rideStatusRank('driver_arrived'), 1);
      expect(rideStatusRank('started'), 2);
      expect(rideStatusRank('completed'), 3);
      expect(rideStatusRank('ended_early'), 3);
      expect(rideStatusRank('cancelled'), -1);
      expect(rideStatusRank('no_show'), -1);
      expect(rideStatusRank('who_knows'), isNull);
      expect(rideStatusRank(null), isNull);
    });

    test('each action moves the ride one step', () {
      expect(QueuedKind.arrive.targetRank, 1);
      expect(QueuedKind.start.targetRank, 2);
      expect(QueuedKind.complete.targetRank, 3);
    });
  });

  group('RideActionReplayer', () {
    late String? status;
    late bool statusThrows;
    late List<String> posts;
    late ReplayPost Function(QueuedKind) answer;
    late List<String> sentSideEffects;
    late RideActionReplayer r;

    QueuedItem item(QueuedKind k) => QueuedItem(
      seq: 1,
      kind: k,
      rideId: 'r1',
      at: DateTime.utc(2026),
      data: const {'lat': 1.0, 'lng': 2.0, 'heading': null},
    );

    setUp(() {
      status = 'driver_assigned';
      statusThrows = false;
      posts = [];
      sentSideEffects = [];
      answer = (_) => const ReplayPost(status: 200, body: '{}');
      r = RideActionReplayer(
        readStatus: (id) async {
          if (statusThrows) throw Exception('offline');
          return status;
        },
        postAction: (k, id) async {
          posts.add('${k.name}:$id');
          return answer(k);
        },
        postLocation: (i) async {
          posts.add('location');
          return answer(QueuedKind.location);
        },
        onActionSent: (k, id, body) => sentSideEffects.add('${k.name}:$id'),
      );
    });

    test('a step the server is behind is sent', () async {
      expect(await r(item(QueuedKind.arrive)), ReplayOutcome.sent);
      expect(posts, ['arrive:r1']);
      expect(sentSideEffects, ['arrive:r1']);
    });

    test(
      'a step the server already took is skipped (never double-complete)',
      () async {
        status = 'completed';
        expect(
          await r(item(QueuedKind.complete)),
          ReplayOutcome.alreadyAdvanced,
        );
        expect(posts, isEmpty);
        status = 'started';
        expect(await r(item(QueuedKind.start)), ReplayOutcome.alreadyAdvanced);
        status = 'driver_arrived';
        expect(await r(item(QueuedKind.arrive)), ReplayOutcome.alreadyAdvanced);
        expect(posts, isEmpty);
        expect(sentSideEffects, isEmpty);
      },
    );

    test('a later step is not skipped by an earlier status', () async {
      status = 'driver_arrived';
      expect(await r(item(QueuedKind.start)), ReplayOutcome.sent);
      status = 'started';
      expect(await r(item(QueuedKind.complete)), ReplayOutcome.sent);
    });

    test('a ride that ended another way ends the replay for it', () async {
      status = 'cancelled';
      expect(await r(item(QueuedKind.arrive)), ReplayOutcome.rideEnded);
      expect(posts, isEmpty);
    });

    test(
      'no network while reading the status: try later, send nothing',
      () async {
        statusThrows = true;
        expect(await r(item(QueuedKind.arrive)), ReplayOutcome.retryLater);
        expect(posts, isEmpty);
      },
    );

    test('an unreadable status lets the POST decide', () async {
      status = null;
      expect(await r(item(QueuedKind.arrive)), ReplayOutcome.sent);
    });

    test('a network error or 5xx on the POST is retried later', () async {
      answer = (_) => const ReplayPost.network();
      expect(await r(item(QueuedKind.arrive)), ReplayOutcome.retryLater);
      answer = (_) => const ReplayPost(status: 503);
      expect(await r(item(QueuedKind.arrive)), ReplayOutcome.retryLater);
      expect(sentSideEffects, isEmpty);
    });

    test(
      'a lost race re-reads the ride and settles on what the server says',
      () async {
        var reads = 0;
        final raced = RideActionReplayer(
          readStatus: (id) async =>
              ++reads == 1 ? 'driver_assigned' : 'driver_arrived',
          postAction: (k, id) async => const ReplayPost(
            status: 409,
            body: '{"detail":{"code":"RIDE_STATE_CHANGED","message":"x"}}',
          ),
          postLocation: (i) async => const ReplayPost(status: 200),
        );
        expect(
          await raced(item(QueuedKind.arrive)),
          ReplayOutcome.alreadyAdvanced,
        );
      },
    );

    test('a start refused for the pickup PIN needs the driver', () async {
      answer = (_) => const ReplayPost(
        status: 403,
        body: '{"detail":"Pickup PIN required"}',
      );
      expect(await r(item(QueuedKind.start)), ReplayOutcome.needsDriver);
    });

    test('any other refusal is dropped', () async {
      answer = (_) => const ReplayPost(status: 400, body: '{"detail":"no"}');
      expect(await r(item(QueuedKind.arrive)), ReplayOutcome.rejected);
    });

    test(
      'a location post: sent, retried on network trouble, dropped if refused',
      () async {
        expect(await r(item(QueuedKind.location)), ReplayOutcome.sent);
        answer = (_) => const ReplayPost.network();
        expect(await r(item(QueuedKind.location)), ReplayOutcome.retryLater);
        answer = (_) => const ReplayPost(status: 404);
        expect(await r(item(QueuedKind.location)), ReplayOutcome.rejected);
      },
    );

    test('reads the status out of a live body', () {
      expect(
        RideActionReplayer.statusFromLiveBody('{"ride":{"status":"started"}}'),
        'started',
      );
      expect(
        RideActionReplayer.statusFromLiveBody('{"status":"driver_arrived"}'),
        'driver_arrived',
      );
      expect(RideActionReplayer.statusFromLiveBody('nope'), isNull);
    });
  });
}
