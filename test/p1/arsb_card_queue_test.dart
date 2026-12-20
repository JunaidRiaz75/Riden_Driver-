// Phase 1 item 5: the ARSB card queue. One card at a time, in priority order:
// anomaly > ride request > trip prompt > next ride > Thrust alert > shift
// brief. Quiet mode holds the low ones during a trip, information cards go by
// themselves after 8 s, stale cards drop out unseen, and every type has its
// own haptic.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';

import '../support/fake_timers.dart';

ArsbCard card(
  String id,
  ArsbCardKind kind, {
  DateTime? expiresAt,
  void Function(ArsbDismissReason)? onDismissed,
}) => ArsbCard(
  id: id,
  kind: kind,
  title: id,
  expiresAt: expiresAt,
  onDismissed: onDismissed,
);

void main() {
  late FakeClock clock;
  late FakeTimers timers;
  late List<ArsbCardKind> haptics;
  late ArsbCardQueue q;

  setUp(() {
    clock = FakeClock();
    timers = FakeTimers(clock: clock);
    haptics = [];
    q = ArsbCardQueue(now: clock.call, timer: timers.create, haptic: haptics.add);
  });
  tearDown(() => q.dispose());

  group('priority and one at a time', () {
    test('the ladder is anomaly, request, swap offer, trip prompt, next ride, '
        'Thrust, brief',
        () {
      expect(
        ArsbCardKind.values.map((k) => k.priority).toList(),
        [0, 1, 2, 3, 4, 5, 6],
      );
      expect(ArsbCardKind.values.first, ArsbCardKind.anomaly);
      expect(ArsbCardKind.values[1], ArsbCardKind.request);
      expect(ArsbCardKind.values.last, ArsbCardKind.brief);
    });

    test('every card waits behind the highest-priority one', () {
      q
        ..submit(card('b', ArsbCardKind.brief))
        ..submit(card('t', ArsbCardKind.thrust))
        ..submit(card('r', ArsbCardKind.request))
        ..submit(card('n', ArsbCardKind.nextRide))
        ..submit(card('a', ArsbCardKind.anomaly));
      expect(q.front!.id, 'a');
      expect(q.waitingCount, 4);
      expect(q.all.map((c) => c.id), ['a', 'r', 'n', 't', 'b']);
    });

    test('a higher-priority card replaces the front; the old one goes back', () {
      q.submit(card('b', ArsbCardKind.brief));
      expect(q.front!.id, 'b');
      q.submit(card('r', ArsbCardKind.request));
      expect(q.front!.id, 'r');
      expect(q.waitingCount, 1);
      q.remove('r');
      expect(q.front!.id, 'b', reason: 'the displaced card comes back');
    });

    test('a lower-priority card waits its turn', () {
      q.submit(card('r', ArsbCardKind.request));
      q.submit(card('t', ArsbCardKind.thrust));
      expect(q.front!.id, 'r');
      expect(q.waitingCount, 1);
    });

    test('equal priority keeps arrival order', () {
      q
        ..submit(card('first', ArsbCardKind.thrust))
        ..submit(card('second', ArsbCardKind.thrust));
      expect(q.front!.id, 'first');
      q.dismissFront();
      expect(q.front!.id, 'second');
    });

    test('submitting an id again replaces the card in place', () {
      q.submit(card('a', ArsbCardKind.thrust));
      q.submit(card('b', ArsbCardKind.thrust));
      q.submit(ArsbCard(id: 'a', kind: ArsbCardKind.thrust, title: 'new'));
      expect(q.all.length, 2);
      expect(q.front!.title, 'new', reason: 'kept its place at the front');
    });

    test('submitIfAbsent never duplicates or replaces', () {
      q.submitIfAbsent(card('a', ArsbCardKind.thrust));
      q.submitIfAbsent(ArsbCard(id: 'a', kind: ArsbCardKind.thrust, title: 'x'));
      expect(q.all.length, 1);
      expect(q.front!.title, 'a');
    });

    test('an empty queue has no front and notifies nobody', () {
      var calls = 0;
      q.addListener(() => calls++);
      expect(q.front, isNull);
      q.remove('missing');
      q.dismissFront();
      expect(calls, 0);
    });
  });

  group('a ride request and the queue', () {
    test('alone, or at the front, it may show', () {
      expect(q.requestMayShow, isTrue);
      q.submit(card('request:1', ArsbCardKind.request));
      expect(q.requestMayShow, isTrue);
    });

    test('a safety check ahead of it makes it wait; it shows when that goes',
        () {
      q.submit(card('request:1', ArsbCardKind.request));
      q.submit(card('a', ArsbCardKind.anomaly));
      expect(q.requestMayShow, isFalse);
      expect(q.front!.id, 'a');
      expect(q.waitingCount, 1, reason: 'the request is "+1 waiting"');
      q.dismissFront();
      expect(q.requestMayShow, isTrue);
      expect(q.front!.id, 'request:1');
    });

    test('a request outranks Thrust, brief and next-ride cards', () {
      q
        ..submit(card('t', ArsbCardKind.thrust))
        ..submit(card('b', ArsbCardKind.brief))
        ..submit(card('n', ArsbCardKind.nextRide));
      expect(q.requestMayShow, isFalse, reason: 'a Thrust card is showing');
      q.submit(card('request:1', ArsbCardKind.request));
      expect(q.requestMayShow, isTrue);
      expect(q.waitingCount, 3, reason: 'they wait behind the request');
    });

    test('it keeps its countdown: it expires on its own while it waits', () {
      q.submit(card('a', ArsbCardKind.anomaly));
      q.submit(
        card(
          'request:1',
          ArsbCardKind.request,
          expiresAt: clock.now.add(const Duration(seconds: 15)),
        ),
      );
      timers.fireDelay(const Duration(seconds: 15));
      expect(q.contains('request:1'), isFalse);
      expect(q.waitingCount, 0);
    });

    test('removing it on answer lets the others up', () {
      q.submit(card('request:1', ArsbCardKind.request));
      q.submit(card('t', ArsbCardKind.thrust));
      q.remove('request:1');
      expect(q.front!.id, 't');
    });
  });

  group('quiet mode during a trip', () {
    test('next ride, Thrust and brief are held; request, anomaly, prompt show',
        () {
      q
        ..submit(card('n', ArsbCardKind.nextRide))
        ..submit(card('t', ArsbCardKind.thrust))
        ..submit(card('b', ArsbCardKind.brief));
      q.setTripActive(true);
      expect(q.front, isNull);
      expect(q.heldCount, 3);
      expect(q.waitingCount, 0, reason: 'held cards are not "waiting"');

      q.submit(card('r', ArsbCardKind.request));
      expect(q.front!.id, 'r');
      q.submit(card('a', ArsbCardKind.anomaly));
      expect(q.front!.id, 'a');
      q.remove('a');
      q.remove('r');
      q.submit(card('p', ArsbCardKind.tripPrompt));
      expect(q.front!.id, 'p');
    });

    test('held cards come back, in order, when the trip ends', () {
      q.setTripActive(true);
      q
        ..submit(card('b', ArsbCardKind.brief))
        ..submit(card('t', ArsbCardKind.thrust));
      expect(q.front, isNull);
      q.setTripActive(false);
      expect(q.front!.id, 't');
      expect(q.waitingCount, 1);
    });

    test('a card already showing is pulled when a trip starts', () {
      q.submit(card('t', ArsbCardKind.thrust));
      expect(q.front!.id, 't');
      q.setTripActive(true);
      expect(q.front, isNull);
    });
  });

  group('auto-dismiss', () {
    test('an information card goes after 8 s, calling onDismissed(auto)', () {
      ArsbDismissReason? why;
      q.submit(card('b', ArsbCardKind.brief, onDismissed: (r) => why = r));
      expect(q.front!.id, 'b');
      expect(timers.active.single.delay, const Duration(seconds: 8));
      timers.fireFirst();
      expect(q.front, isNull);
      expect(why, ArsbDismissReason.auto);
    });

    test('the clock starts when the card reaches the front, not on arrival', () {
      q.submit(card('r', ArsbCardKind.request));
      q.submit(card('b', ArsbCardKind.brief));
      clock.advance(const Duration(seconds: 30));
      q.remove('r');
      // The brief only just took the front: a full 8 s from now.
      expect(timers.active.single.delay, const Duration(seconds: 8));
    });

    test('a decision card (anomaly, request, Thrust) does not time out', () {
      q.submit(card('a', ArsbCardKind.anomaly));
      expect(timers.active, isEmpty);
      q.remove('a');
      q.submit(card('t', ArsbCardKind.thrust));
      expect(timers.active, isEmpty);
    });

    test('a swipe dismisses the front card and tells it', () {
      ArsbDismissReason? why;
      q.submit(card('t', ArsbCardKind.thrust, onDismissed: (r) => why = r));
      q.dismissFront();
      expect(q.front, isNull);
      expect(why, ArsbDismissReason.swiped);
    });

    test('remove() does not count as a dismissal', () {
      var called = false;
      q.submit(card('t', ArsbCardKind.thrust, onDismissed: (_) => called = true));
      q.remove('t');
      expect(called, isFalse);
    });
  });

  group('stale cards', () {
    test('a card past its expiry drops out without ever being shown', () {
      q.submit(
        card(
          't',
          ArsbCardKind.thrust,
          expiresAt: clock.now.add(const Duration(minutes: 2)),
        ),
      );
      q.submit(card('b', ArsbCardKind.brief));
      clock.advance(const Duration(minutes: 3));
      expect(q.front!.id, 'b');
      expect(q.contains('t'), isFalse);
    });

    test('the front card expiring hands over to the next', () {
      q.submit(
        card(
          'r',
          ArsbCardKind.request,
          expiresAt: clock.now.add(const Duration(seconds: 15)),
        ),
      );
      q.submit(card('t', ArsbCardKind.thrust));
      expect(q.front!.id, 'r');
      timers.fireDelay(const Duration(seconds: 15));
      expect(q.front!.id, 't');
    });
  });

  group('haptics', () {
    test('each type plays its own weight', () {
      expect(ArsbCardKind.anomaly.haptic, ArsbCardHaptic.heavy);
      expect(ArsbCardKind.request.haptic, ArsbCardHaptic.medium);
      expect(ArsbCardKind.thrust.haptic, ArsbCardHaptic.doubleLight);
      expect(ArsbCardKind.brief.haptic, ArsbCardHaptic.none);
      expect(ArsbCardKind.nextRide.haptic, ArsbCardHaptic.none);
    });

    test('the haptic fires when a card TAKES the front, once', () {
      q.submit(card('b', ArsbCardKind.brief));
      q.submit(card('t', ArsbCardKind.thrust)); // takes the front
      q.submit(card('t2', ArsbCardKind.brief)); // waits: no haptic
      expect(haptics, [ArsbCardKind.brief, ArsbCardKind.thrust]);
    });

    test('refreshing the front card in place does not buzz again', () {
      q.submit(card('t', ArsbCardKind.thrust));
      q.submit(ArsbCard(id: 't', kind: ArsbCardKind.thrust, title: 'again'));
      expect(haptics, [ArsbCardKind.thrust]);
    });

    test('a card coming back to the front buzzes again', () {
      q.submit(card('t', ArsbCardKind.thrust));
      q.submit(card('r', ArsbCardKind.request));
      q.remove('r');
      expect(haptics, [
        ArsbCardKind.thrust,
        ArsbCardKind.request,
        ArsbCardKind.thrust,
      ]);
    });
  });

  test('clear() empties the queue and the wake-up timer', () {
    q.submit(card('b', ArsbCardKind.brief));
    q.clear();
    expect(q.front, isNull);
    expect(timers.active, isEmpty);
  });

  test('removeKind() takes every card of a type', () {
    q
      ..submit(card('r1', ArsbCardKind.request))
      ..submit(card('r2', ArsbCardKind.request))
      ..submit(card('t', ArsbCardKind.thrust));
    q.removeKind(ArsbCardKind.request);
    expect(q.all.map((c) => c.id), ['t']);
  });
}
