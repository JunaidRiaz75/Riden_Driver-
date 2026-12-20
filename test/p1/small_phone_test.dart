// The Phase 1 surfaces on a small phone (320 px wide) at the largest text
// scale the ARSB brief tests (1.3x): nothing overflows, in light and dark.
// The test font is wide (every glyph a full em), so this is a hard case.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/widgets/arsb_card_queue_host.dart';
import 'package:riden_driver_app/widgets/trip_complete_sheet.dart';
import 'package:riden_driver_app/widgets/trip_prompt_cards.dart';

import '../support/arsb_test_app.dart';

void main() {
  arsbTestSetUp();

  const small = Size(320, 640);

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('queue cards fit 320 px at 1.3x ($mode)', (tester) async {
      useSurface(tester, size: small);
      final q = ArsbCardQueue(haptic: (_) {});
      addTearDown(q.dispose);
      q
        ..submit(
          ArsbCard(
            id: 'a',
            kind: ArsbCardKind.anomaly,
            eyebrow: 'ARSB · safety check',
            title: 'Unexpected stop · 3 min',
            body: "You've stopped off-route on W 4th Ave. Is everything OK?",
            actions: [
              ArsbCardAction(label: "We're OK", onPressed: () {}),
              ArsbCardAction(
                label: 'Get help',
                onPressed: () {},
                primary: true,
                destructive: true,
              ),
            ],
          ),
        )
        ..submit(
          ArsbCard(
            id: 'n',
            kind: ArsbCardKind.nextRide,
            eyebrow: 'ARSB · next ride',
            title: 'Next ride lined up',
            body: 'Priya · pickup 0.4 km from this drop-off',
            money: r'C$14.80',
            actions: [
              ArsbCardAction(label: 'Release', onPressed: () {}),
              ArsbCardAction(label: 'Keep', onPressed: () {}, primary: true),
            ],
          ),
        );
      await tester.pumpWidget(
        arsbTestApp(
          Scaffold(body: Stack(children: [ArsbCardQueueHost(queue: q)])),
          scaffold: false,
          dark: dark,
          size: small,
          textScale: 1.3,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      q.dismissFront();
      await tester.pump(const Duration(milliseconds: 400));
      q.clear(); // no pending 8 s auto-dismiss timer at the end
    });

    testWidgets('the two trip cards fit 320 px at 1.3x ($mode)', (tester) async {
      useSurface(tester, size: small);
      final q = ArsbCardQueue(haptic: (_) {});
      addTearDown(q.dispose);
      q.submit(
        autoArriveCard(
          rideId: 'r',
          passengerName: 'Marcus Lee',
          pickupAddress: 'YVR · Domestic Arrivals, Level 2, Departures Rd',
          arrivedAt: DateTime.now(),
          onWrongLocation: () {},
        ),
      );
      await tester.pumpWidget(
        arsbTestApp(
          Scaffold(body: Stack(children: [ArsbCardQueueHost(queue: q)])),
          scaffold: false,
          dark: dark,
          size: small,
          textScale: 1.3,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      q.removeKind(ArsbCardKind.tripPrompt);
      q.submit(
        atDestinationCard(
          rideId: 'r',
          destinationAddress: 'Kitsilano Beach · 1499 Arbutus St, Vancouver',
          earnLabel: r'C$124.60',
          onComplete: () async {},
          onNotYet: () {},
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('Trip complete fits 320 px at 1.3x ($mode)', (tester) async {
      useSurface(tester, size: small);
      await tester.pumpWidget(
        arsbTestApp(
          TripCompleteSheet(
            net: 124.60,
            tip: 15,
            symbol: r'C$',
            todayBefore: 1057.83,
            todayAfter: 1197.43,
            passengerName: 'Marcus',
            onFindNext: () {},
            onRate: () {},
          ),
          scaffold: false,
          dark: dark,
          size: small,
          textScale: 1.3,
        ),
      );
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
    });
  }
}
