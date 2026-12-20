// Phase 1 items 3 and 4: the two trip cards (design preview, screens 05 and
// 06), and the offline banner (screen 04).

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/widgets/arsb_card_queue_host.dart';
import 'package:riden_driver_app/widgets/connection_banner.dart';
import 'package:riden_driver_app/widgets/trip_prompt_cards.dart';

import '../support/arsb_test_app.dart';
import '../support/fake_timers.dart';

void main() {
  arsbTestSetUp();

  group('helpers', () {
    test('waitClock is m:ss', () {
      expect(waitClock(const Duration(seconds: 42)), '0:42');
      expect(waitClock(const Duration(seconds: 61)), '1:01');
      expect(waitClock(const Duration(minutes: 12, seconds: 5)), '12:05');
      expect(waitClock(const Duration(seconds: -4)), '0:00');
    });

    test('the first name only', () {
      expect(firstNameOf('Marcus Lee'), 'Marcus');
      expect(firstNameOf('  Priya  '), 'Priya');
      expect(firstNameOf(''), 'your passenger');
    });
  });

  group('auto-arrive card (screen 05)', () {
    testWidgets('says arrived, who is awaited, the wait, and who was told',
        (tester) async {
      useSurface(tester);
      var wrong = 0;
      final arrivedAt = DateTime.utc(2026, 10, 1, 12);
      var now = arrivedAt.add(const Duration(seconds: 42));
      await tester.pumpWidget(
        arsbTestApp(
          Scaffold(
            body: AutoArriveCardBody(
              passengerName: 'Marcus Lee',
              pickupAddress: 'YVR · Domestic Arrivals',
              arrivedAt: arrivedAt,
              onWrongLocation: () => wrong++,
              now: () => now,
            ),
          ),
          scaffold: false,
        ),
      );
      expect(find.text("You've arrived at pickup"), findsOneWidget);
      expect(
        find.text('Waiting for Marcus · YVR · Domestic Arrivals'),
        findsOneWidget,
      );
      expect(find.text('Passenger notified'), findsOneWidget);
      expect(find.byKey(const Key('auto-arrive-wait')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('auto-arrive-wait'))).data,
        '0:42',
      );

      now = arrivedAt.add(const Duration(seconds: 61));
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.widget<Text>(find.byKey(const Key('auto-arrive-wait'))).data,
        '1:01',
        reason: 'the wait timer counts up every second',
      );

      await tester.tap(find.byKey(const Key('auto-arrive-wrong')));
      expect(wrong, 1);
    });

    testWidgets('the wait timer uses DM Mono with tabular figures',
        (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          Scaffold(
            body: AutoArriveCardBody(
              passengerName: 'A',
              pickupAddress: '',
              arrivedAt: DateTime.utc(2026),
              onWrongLocation: () {},
              now: () => DateTime.utc(2026),
            ),
          ),
          scaffold: false,
        ),
      );
      final style = tester
          .widget<Text>(find.byKey(const Key('auto-arrive-wait')))
          .style!;
      expect(style.fontFamily, 'DM Mono');
      expect(style.fontFeatures, isNotEmpty);
    });
  });

  group('At destination card (screen 06)', () {
    testWidgets('shows the address and what the driver will earn, nothing else',
        (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          Scaffold(
            body: AtDestinationCardBody(
              destinationAddress: 'Kitsilano Beach · 1499 Arbutus St',
              earnLabel: r'C$24.60',
              onComplete: () async {},
              onNotYet: () {},
            ),
          ),
          scaffold: false,
        ),
      );
      expect(find.text('At destination?'), findsOneWidget);
      expect(find.text('Kitsilano Beach · 1499 Arbutus St'), findsOneWidget);
      expect(find.text("You'll earn"), findsOneWidget);
      expect(find.text(r'C$24.60'), findsOneWidget);
      expect(find.text('Complete trip'), findsOneWidget);
      expect(find.text('Not yet · keep driving'), findsOneWidget);
    });

    testWidgets('no estimate from the server: no "You\'ll earn" row, no guess',
        (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          Scaffold(
            body: AtDestinationCardBody(
              destinationAddress: 'Somewhere',
              earnLabel: null,
              onComplete: () async {},
              onNotYet: () {},
            ),
          ),
          scaffold: false,
        ),
      );
      expect(find.text("You'll earn"), findsNothing);
    });

    testWidgets('Complete trip runs the complete flow once, even if tapped twice',
        (tester) async {
      var completes = 0;
      final gate = ValueNotifier<bool>(false);
      await tester.pumpWidget(
        arsbTestApp(
          Scaffold(
            body: AtDestinationCardBody(
              destinationAddress: 'X',
              earnLabel: null,
              onComplete: () async {
                completes++;
                await Future<void>.delayed(const Duration(milliseconds: 50));
                gate.value = true;
              },
              onNotYet: () {},
            ),
          ),
          scaffold: false,
        ),
      );
      await tester.tap(find.byKey(const Key('at-destination-complete')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('at-destination-complete')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(completes, 1);
      expect(gate.value, isTrue);
    });

    testWidgets('"Not yet" calls its callback and completes nothing',
        (tester) async {
      var completes = 0;
      var notYet = 0;
      await tester.pumpWidget(
        arsbTestApp(
          Scaffold(
            body: AtDestinationCardBody(
              destinationAddress: 'X',
              earnLabel: null,
              onComplete: () async => completes++,
              onNotYet: () => notYet++,
            ),
          ),
          scaffold: false,
        ),
      );
      await tester.tap(find.byKey(const Key('at-destination-not-yet')));
      expect(notYet, 1);
      expect(completes, 0);
    });

    testWidgets('inside the queue host it wears the ARSB signature and sits '
        'at the bottom', (tester) async {
      useSurface(tester);
      final q = ArsbCardQueue(haptic: (_) {});
      q.submit(
        atDestinationCard(
          rideId: 'r1',
          destinationAddress: 'Kitsilano Beach',
          earnLabel: r'C$24.60',
          onComplete: () async {},
          onNotYet: () {},
        ),
      );
      await tester.pumpWidget(
        arsbTestApp(
          Scaffold(
            body: Stack(children: [ArsbCardQueueHost(queue: q)]),
          ),
          scaffold: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('arsb-citron-bar')), findsOneWidget);
      expect(find.text('ARSB · AT DESTINATION'), findsOneWidget);
      expect(find.byType(Dismissible), findsNothing);
      expect(
        tester.getBottomLeft(find.byKey(const Key('arsb-citron-bar'))).dy,
        greaterThan(800),
      );
      q.dispose();
    });
  });

  group('ConnectionBanner (screen 04)', () {
    late FakeTimers timers;
    late MemoryOfflineQueueStore store;
    late ConnectionMonitor monitor;
    late OfflineActionQueue queue;

    setUp(() async {
      timers = FakeTimers();
      store = MemoryOfflineQueueStore();
      monitor = ConnectionMonitor(
        changes: const Stream.empty(),
        current: () async => [ConnectivityResult.wifi],
        probe: () async => true,
        timer: timers.create,
      );
      queue = OfflineActionQueue(
        store: store,
        monitor: monitor,
        timer: timers.create,
      )..replayer = (item) async => ReplayOutcome.sent;
      await queue.init();
    });
    tearDown(() {
      queue.dispose();
      monitor.dispose();
    });

    Future<void> pump(WidgetTester tester, {required bool active}) async {
      useSurface(tester);
      await tester.pumpWidget(
        arsbTestApp(
          Scaffold(
            body: Stack(
              children: [
                ConnectionBanner(
                  monitor: monitor,
                  queue: queue,
                  active: active,
                  timer: timers.create,
                ),
              ],
            ),
          ),
          scaffold: false,
        ),
      );
    }

    testWidgets('online: nothing', (tester) async {
      await pump(tester, active: true);
      expect(find.byKey(const Key('connection-offline')), findsNothing);
      expect(find.byKey(const Key('connection-back')), findsNothing);
    });

    testWidgets('offline mid-ride: amber banner with the saved-taps promise',
        (tester) async {
      await pump(tester, active: true);
      await monitor.onTransport([ConnectivityResult.none]);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Connection lost'), findsOneWidget);
      expect(
        find.text(
          "Your taps are saved and will send when you're back online.",
        ),
        findsOneWidget,
      );
      expect(find.text('Retrying'), findsOneWidget);
      expect(find.byKey(const Key('connection-queued')), findsNothing);
    });

    testWidgets('the chip lists what is queued, in order', (tester) async {
      await pump(tester, active: true);
      await monitor.onTransport([ConnectivityResult.none]);
      queue
        ..enqueueAction(QueuedKind.arrive, 'r1')
        ..enqueueLocation('r1', 1, 2, null)
        ..enqueueAction(QueuedKind.start, 'r1');
      await tester.pump(const Duration(milliseconds: 400));
      final chip = find.byKey(const Key('connection-queued'));
      expect(chip, findsOneWidget);
      expect(
        tester.widget<Text>(find.descendant(of: chip, matching: find.byType(Text))).textSpan!.toPlainText(),
        '2 queued · Arrived, Start Ride',
        reason: 'location posts are not taps',
      );
    });

    testWidgets('offline but not on a ride: no banner (today)', (tester) async {
      await pump(tester, active: false);
      await monitor.onTransport([ConnectivityResult.none]);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('connection-offline')), findsNothing);
    });

    testWidgets('back online: green, how many taps went, then it hides itself',
        (tester) async {
      await pump(tester, active: true);
      await monitor.onTransport([ConnectivityResult.none]);
      queue
        ..enqueueAction(QueuedKind.arrive, 'r1')
        ..enqueueAction(QueuedKind.start, 'r1');
      await tester.pump(const Duration(milliseconds: 400));
      await monitor.onTransport([ConnectivityResult.wifi]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('connection-offline')), findsNothing);
      expect(find.text('Back online'), findsOneWidget);
      expect(
        find.textContaining('saved taps sent'),
        findsOneWidget,
      );
      expect(find.textContaining('trip is in sync'), findsOneWidget);

      timers.fireDelay(const Duration(seconds: 4));
      await tester.pump();
      expect(find.byKey(const Key('connection-back')), findsNothing);
    });

    testWidgets('a blip with nothing sent says the trip is in sync',
        (tester) async {
      await pump(tester, active: true);
      await monitor.onTransport([ConnectivityResult.none]);
      await tester.pump(const Duration(milliseconds: 400));
      await monitor.onTransport([ConnectivityResult.wifi]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Trip is in sync'), findsOneWidget);
    });
  });
}
