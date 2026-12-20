// Phase 1 items 3 and 4 wiring: `near_destination` from GET .../live (API
// #269) with a local 60 m fallback on a good fix; "Not yet" hides the card
// until the driver has left and come back; auto-arrive and "At destination?"
// cards go through the one-at-a-time queue; flag off = nothing happens.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/models/gps_fix.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/services/auto_arrive.dart';
import 'package:riden_driver_app/services/near_destination.dart';
import 'package:riden_driver_app/services/p1_trip_lifecycle.dart';
import 'package:riden_driver_app/widgets/trip_prompt_cards.dart';

import '../support/arsb_test_app.dart';

const _destLat = 49.2900;
const _destLng = -123.1000;

GpsFix at({double dLat = 0, double acc = 6, double kmh = 1}) => GpsFix(
  lat: _destLat + dLat,
  lng: _destLng,
  accuracyM: acc,
  speedMps: kmh / 3.6,
  at: DateTime.utc(2026),
);

void main() {
  arsbTestSetUp();

  group('parseNearDestination', () {
    test('a bool at the top or in the nested block', () {
      expect(parseNearDestination({'near_destination': true}), isTrue);
      expect(parseNearDestination({'near_destination': false}), isFalse);
      expect(
        parseNearDestination({}, {'near_destination': true}),
        isTrue,
      );
    });

    test('a small map, a number or a string', () {
      expect(
        parseNearDestination({'near_destination': {'near': true}}),
        isTrue,
      );
      expect(parseNearDestination({'near_destination': 0}), isFalse);
      expect(parseNearDestination({'near_destination': 'True'}), isTrue);
    });

    test('absent or unreadable is null: fall back to the local check', () {
      expect(parseNearDestination({}), isNull);
      expect(parseNearDestination({'near_destination': null}), isNull);
      expect(parseNearDestination({'near_destination': 'maybe'}), isNull);
    });
  });

  group('LocalNearDestination (the fallback)', () {
    late LocalNearDestination near;
    setUp(() => near = LocalNearDestination());

    test('within 60 m on a good fix is near', () {
      // 0.0004 deg lat is ~44 m.
      expect(near.update(at(dLat: 0.0004), _destLat, _destLng), isTrue);
    });

    test('beyond 60 m is not near', () {
      // 0.0008 deg lat is ~89 m.
      expect(near.update(at(dLat: 0.0008), _destLat, _destLng), isFalse);
    });

    test('a bad fix never makes it near', () {
      expect(near.update(at(acc: 30), _destLat, _destLng), isFalse);
      expect(near.update(at(acc: 0), _destLat, _destLng), isFalse);
      expect(near.update(at(acc: 12.5), _destLat, _destLng), isFalse);
    });

    test('once near it stays near through a wobble, until 120 m', () {
      near.update(at(), _destLat, _destLng);
      expect(near.update(at(dLat: 0.0008, acc: 40), _destLat, _destLng), isTrue);
      expect(near.update(at(dLat: 0.0020), _destLat, _destLng), isFalse);
    });
  });

  group('AtDestinationGate', () {
    test('shows while near, hides when away', () {
      final g = AtDestinationGate();
      expect(g.update(false), isFalse);
      expect(g.update(true), isTrue);
      expect(g.update(false), isFalse);
    });

    test('"Not yet" keeps it hidden until the driver leaves and returns', () {
      final g = AtDestinationGate();
      g.update(true);
      g.dismiss();
      expect(g.update(true), isFalse, reason: 'still parked there');
      expect(g.update(true), isFalse);
      expect(g.update(false), isFalse); // drove off
      expect(g.update(true), isTrue, reason: 'stopped a second time');
    });
  });

  group('P1TripLifecycle', () {
    late StreamController<GpsFix> fixes;
    late StreamController<bool?> serverChanges;
    late ArsbCardQueue queue;
    late bool? server;
    late bool stops;
    late List<(String, double, double)> arriveCalls;
    late AutoArriveResult arriveAnswer;
    late int applied;
    late int completed;
    late P1TripLifecycle p1;

    const info = TripInfo(
      rideId: 'r1',
      passengerName: 'Marcus Lee',
      pickupAddress: 'YVR Domestic Arrivals',
      destinationAddress: 'Kitsilano Beach',
      earnLabel: r'C$24.60',
    );

    setUp(() {
      AutoArriveController.unsupportedApi = false;
      fixes = StreamController<GpsFix>.broadcast(sync: true);
      serverChanges = StreamController<bool?>.broadcast(sync: true);
      queue = ArsbCardQueue(haptic: (_) {});
      server = null;
      stops = false;
      arriveCalls = [];
      arriveAnswer = const AutoArriveResult(AutoArriveOutcome.arrived);
      applied = 0;
      completed = 0;
      p1 = P1TripLifecycle(
        queue: queue,
        fixes: fixes.stream,
        pickup: () => [_destLat, _destLng],
        destination: () => [_destLat, _destLng],
        hasPendingStops: () => stops,
        serverNear: () => server,
        serverNearChanges: serverChanges.stream,
        postAutoArrive: (id, a, s) async {
          arriveCalls.add((id, a, s));
          return arriveAnswer;
        },
        applyArrival: () async {
          applied++;
          return DateTime.utc(2026);
        },
        completeTrip: () async => completed++,
      );
    });
    tearDown(() async {
      FeatureFlags.resetForTests();
      p1.dispose();
      queue.dispose();
      await fixes.close();
      await serverChanges.close();
    });

    Future<void> drive(int n, GpsFix f) async {
      for (var i = 0; i < n; i++) {
        fixes.add(f);
        await pumpEventQueue();
      }
    }

    group('flags off (today)', () {
      test('nothing listens to GPS and no card is ever made', () async {
        p1.sync(TripLeg.toPickup, info);
        p1.sync(TripLeg.onTrip, info);
        expect(fixes.hasListener, isFalse);
        expect(serverChanges.hasListener, isFalse);
        server = true;
        expect(queue.all, isEmpty);
        expect(arriveCalls, isEmpty);
      });
    });

    group('auto-arrive', () {
      setUp(() => FeatureFlags.autoArrive = true);

      test('arrives on steady GPS, applies the arrival, shows the card',
          () async {
        p1.sync(TripLeg.toPickup, info);
        await drive(3, at(dLat: 0.0001));
        expect(arriveCalls.length, 1);
        expect(arriveCalls.single.$1, 'r1');
        expect(applied, 1);
        final card = queue.front!;
        expect(card.id, autoArriveCardId('r1'));
        expect(card.kind, ArsbCardKind.tripPrompt);
        expect(card.eyebrow, 'ARSB · auto-arrive');
      });

      test('the card goes once the trip starts', () async {
        p1.sync(TripLeg.toPickup, info);
        await drive(3, at(dLat: 0.0001));
        p1.sync(TripLeg.atPickup, info);
        expect(queue.front, isNotNull, reason: 'still waiting for the rider');
        p1.sync(TripLeg.onTrip, info);
        expect(queue.contains(autoArriveCardId('r1')), isFalse);
      });

      test('"location is wrong" removes the card and leaves manual flow',
          () async {
        p1.sync(TripLeg.toPickup, info);
        await drive(3, at(dLat: 0.0001));
        // The card's own callback removes it; nothing else is called.
        queue.remove(autoArriveCardId('r1'));
        expect(queue.front, isNull);
        expect(applied, 1);
        expect(completed, 0);
      });

      test('bad GPS never reaches the server', () async {
        p1.sync(TripLeg.toPickup, info);
        await drive(10, at(dLat: 0.0001, acc: 30));
        expect(arriveCalls, isEmpty);
        expect(queue.front, isNull);
      });

      test('AUTO_ARRIVE_DISABLED: silent, no card, no more tries', () async {
        arriveAnswer = const AutoArriveResult(AutoArriveOutcome.disabled);
        p1.sync(TripLeg.toPickup, info);
        await drive(10, at(dLat: 0.0001));
        expect(arriveCalls.length, 1);
        expect(applied, 0);
        expect(queue.front, isNull);
      });

      test('repeated sync() for the same ride starts one watcher', () async {
        p1.sync(TripLeg.toPickup, info);
        p1.sync(TripLeg.toPickup, info);
        p1.sync(TripLeg.toPickup, info);
        await drive(3, at(dLat: 0.0001));
        expect(arriveCalls.length, 1);
      });

      test('leaving the pickup leg stops watching', () async {
        p1.sync(TripLeg.toPickup, info);
        p1.sync(TripLeg.none);
        expect(fixes.hasListener, isFalse);
      });
    });

    group('"At destination?"', () {
      setUp(() => FeatureFlags.atDestinationPrompt = true);

      test('the server saying near shows the card with Complete', () async {
        p1.sync(TripLeg.onTrip, info);
        expect(queue.front, isNull);
        server = true;
        serverChanges.add(true);
        final card = queue.front!;
        expect(card.id, atDestinationCardId('r1'));
        expect(card.eyebrow, 'ARSB · at destination');
        expect(card.swipeDismissible, isFalse);
      });

      test('the server saying NOT near beats a close GPS fix', () async {
        server = false;
        p1.sync(TripLeg.onTrip, info);
        await drive(3, at(dLat: 0.0001));
        expect(queue.front, isNull);
      });

      test('server field absent: the local 60 m check on a good fix', () async {
        p1.sync(TripLeg.onTrip, info);
        await drive(1, at(dLat: 0.002)); // ~220 m
        expect(queue.front, isNull);
        await drive(1, at(dLat: 0.0003, acc: 40)); // close but bad fix
        expect(queue.front, isNull);
        await drive(1, at(dLat: 0.0003)); // ~33 m, good fix
        expect(queue.front?.id, atDestinationCardId('r1'));
      });

      test('it never completes by itself', () async {
        server = true;
        p1.sync(TripLeg.onTrip, info);
        await drive(5, at());
        expect(queue.front, isNotNull);
        expect(completed, 0);
      });

      test('ride stops still ahead: no prompt, even if the server says near',
          () async {
        stops = true;
        server = true;
        p1.sync(TripLeg.onTrip, info);
        serverChanges.add(true);
        expect(queue.front, isNull);
      });

      testWidgets('"Not yet" hides it until the next time the car stops there',
          (tester) async {
        server = true;
        p1.sync(TripLeg.onTrip, info);
        expect(queue.front, isNotNull);
        await tester.pumpWidget(
          arsbTestApp(Builder(builder: queue.front!.builder!)),
        );
        await tester.tap(find.byKey(const Key('at-destination-not-yet')));
        await tester.pump();
        expect(queue.front, isNull);
        serverChanges.add(true);
        expect(queue.front, isNull, reason: 'still there: stays hidden');
        server = false;
        serverChanges.add(false);
        server = true;
        serverChanges.add(true);
        expect(queue.front, isNotNull, reason: 'a second stop asks again');
      });

      test('leaving the trip removes the card and stops listening', () async {
        server = true;
        p1.sync(TripLeg.onTrip, info);
        expect(queue.front, isNotNull);
        p1.sync(TripLeg.none);
        expect(queue.front, isNull);
        expect(fixes.hasListener, isFalse);
      });
    });

    test('quiet mode follows the leg', () {
      p1.sync(TripLeg.toPickup, info);
      expect(queue.tripActive, isTrue);
      p1.sync(TripLeg.none);
      expect(queue.tripActive, isFalse);
    });
  });
}
