// Wrong-car swap, driver side: the "This rider booked another car" dialog
// (design preview screen 3), the "Pick up Sam instead?" offer card in the
// ride request card's look with its countdown (screen 4), the swapped-away
// banner, and the card as a queue entry.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/ride_swap.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/widgets/arsb_card_queue_host.dart';
import 'package:riden_driver_app/widgets/ride_swap_widgets.dart';

import '../support/arsb_test_app.dart';

SwapOffer offerEndingAt(DateTime end) => SwapOffer(
  rideId: 'ride-sam',
  riderFirstName: 'Sam',
  pickupShort: 'Waterfront Stn, Cordova St',
  dropoffShort: 'Kitsilano Beach',
  rideType: 'Comfort',
  expiresAt: end,
);

void main() {
  arsbTestSetUp();

  group('SwapAvailableDialog', () {
    const swap = SwapCandidate(
      rideId: 'ride-priya',
      riderFirstName: 'Priya',
      dropoffShort: 'Granville St & W 4th Ave',
      rideType: 'Standard',
    );

    Future<List<bool?>> open(WidgetTester tester, {SwapCandidate s = swap}) async {
      final results = <bool?>[];
      await tester.pumpWidget(GetMaterialApp(home: const Scaffold()));
      Get.dialog<bool>(
        SwapAvailableDialog(swap: s, currentRiderFirstName: 'Sam'),
        barrierDismissible: false,
      ).then(results.add);
      await tester.pumpAndSettle();
      return results;
    }

    testWidgets('shows the rider, drop-off, ride type and the note',
        (tester) async {
      await open(tester);
      expect(find.text('This rider booked another car'), findsOneWidget);
      expect(find.text('Priya'), findsOneWidget);
      expect(find.text('Granville St & W 4th Ave'), findsOneWidget);
      expect(find.text('Standard'), findsOneWidget);
      expect(
        find.text(
          'Sam will be offered to Priya\'s original driver, or matched again '
          'with the price kept.',
        ),
        findsOneWidget,
      );
      expect(find.text('Take Priya\'s trip'), findsOneWidget);
      expect(find.text('Back'), findsOneWidget);
      // Drivers never see a fare or a PIN here.
      expect(find.textContaining(r'$'), findsNothing);
      expect(find.textContaining('PIN belongs'), findsOneWidget);
    });

    testWidgets('Take pops true, Back pops false', (tester) async {
      var r = await open(tester);
      await tester.tap(find.byKey(const ValueKey('swap-take')));
      await tester.pumpAndSettle();
      expect(r, [true]);

      r = await open(tester);
      await tester.tap(find.byKey(const ValueKey('swap-back')));
      await tester.pumpAndSettle();
      expect(r, [false]);
    });

    testWidgets('a candidate with no details still reads sensibly',
        (tester) async {
      await open(
        tester,
        s: const SwapCandidate(
          rideId: 'r',
          riderFirstName: '',
          dropoffShort: '',
          rideType: '',
        ),
      );
      expect(find.text('Take this trip'), findsOneWidget);
      expect(find.text('Drop-off'), findsNothing);
      expect(find.text('Ride type'), findsNothing);
    });
  });

  group('SwapOfferCard', () {
    late DateTime clock;
    late List<String> calls;

    Future<void> pumpCard(
      WidgetTester tester,
      SwapOffer offer, {
      bool accepting = false,
    }) async {
      useSurface(tester);
      calls = [];
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            Align(
              alignment: Alignment.bottomCenter,
              child: SwapOfferCard(
                offer: offer,
                isAccepting: accepting,
                now: () => clock,
                onAccept: () => calls.add('accept'),
                onDecline: () => calls.add('decline'),
                onExpired: () => calls.add('expired'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    setUp(() => clock = DateTime(2026, 10, 20, 9));

    testWidgets('says who, where and which ride type', (tester) async {
      await pumpCard(tester, offerEndingAt(clock.add(const Duration(seconds: 60))));
      expect(find.text('Pick up Sam instead?'), findsOneWidget);
      expect(find.text('Waterfront Stn, Cordova St'), findsOneWidget);
      expect(find.text('Kitsilano Beach'), findsOneWidget);
      expect(find.text('Comfort'), findsOneWidget);
      expect(find.text('Pickup'), findsOneWidget);
      expect(find.text('Destination'), findsOneWidget);
      expect(find.byKey(const ValueKey('swap-offer-ring')), findsOneWidget);
      expect(find.textContaining(r'$'), findsNothing);
    });

    testWidgets('Accept and Decline call back', (tester) async {
      await pumpCard(tester, offerEndingAt(clock.add(const Duration(seconds: 60))));
      await tester.tap(find.byKey(const ValueKey('swap-accept')));
      await tester.tap(find.byKey(const ValueKey('swap-decline')));
      expect(calls, ['accept', 'decline']);
    });

    testWidgets('while Accept is in flight both buttons are inert',
        (tester) async {
      await pumpCard(
        tester,
        offerEndingAt(clock.add(const Duration(seconds: 60))),
        accepting: true,
      );
      await tester.tap(find.byKey(const ValueKey('swap-accept')));
      await tester.tap(find.byKey(const ValueKey('swap-decline')));
      expect(calls, isEmpty);
    });

    testWidgets('the countdown ends at expires_at and says so once',
        (tester) async {
      await pumpCard(tester, offerEndingAt(clock.add(const Duration(seconds: 3))));
      for (var i = 0; i < 2; i++) {
        clock = clock.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      expect(calls, isEmpty);
      clock = clock.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(calls, ['expired']);
      clock = clock.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(calls, ['expired']);
    });

    testWidgets('"Same spot · N m away" shows only when the distance is known',
        (tester) async {
      await pumpCard(
        tester,
        SwapOffer(
          rideId: 'r',
          riderFirstName: 'Sam',
          pickupShort: 'A',
          dropoffShort: 'B',
          rideType: 'Comfort',
          expiresAt: clock.add(const Duration(seconds: 60)),
          pickupDistanceM: 40,
        ),
      );
      expect(find.text('Same spot · 40 m away'), findsOneWidget);

      await pumpCard(tester, offerEndingAt(clock.add(const Duration(seconds: 60))));
      expect(find.byKey(const ValueKey('swap-offer-subtitle')), findsNothing);
      expect(find.textContaining('Same spot'), findsNothing);
    });

    testWidgets('a nameless offer still has a title', (tester) async {
      await pumpCard(
        tester,
        SwapOffer(
          rideId: 'r',
          riderFirstName: '',
          pickupShort: '',
          dropoffShort: '',
          rideType: '',
          expiresAt: clock.add(const Duration(seconds: 30)),
        ),
      );
      expect(find.text('Pick up another rider instead?'), findsOneWidget);
      expect(find.text('Pickup'), findsNothing);
    });
  });

  group('as a queue entry', () {
    late ArsbCardQueue q;
    setUp(() => q = ArsbCardQueue(haptic: (_) {}));
    tearDown(() => q.dispose());

    testWidgets('the host draws the card with no ARSB frame', (tester) async {
      useSurface(tester);
      q.submit(
        swapOfferQueueCard(
          offer: offerEndingAt(DateTime.now().add(const Duration(seconds: 60))),
          onAccept: () {},
          onDecline: () {},
          onExpired: () {},
        ),
      );
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            Scaffold(
              body: Stack(
                children: [
                  const SizedBox.expand(),
                  ArsbCardQueueHost(queue: q),
                ],
              ),
            ),
            scaffold: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('swap-offer-card')), findsOneWidget);
      expect(find.byKey(const Key('arsb-citron-bar')), findsNothing);
      expect(find.byType(Dismissible), findsNothing);
      expect(q.front!.kind, ArsbCardKind.swapOffer);
      q.clear(); // cancels the queue's expiry timer
      await tester.pumpWidget(const SizedBox());
    });

    test('a swap offer sits right behind a ride request', () {
      ArsbCard c(String id, ArsbCardKind k) => ArsbCard(id: id, kind: k);
      q
        ..submit(c('t', ArsbCardKind.tripPrompt))
        ..submit(c('s', ArsbCardKind.swapOffer))
        ..submit(c('r', ArsbCardKind.request));
      expect(q.all.map((x) => x.id), ['r', 's', 't']);
      expect(q.requestMayShow, isTrue);
    });
  });

  testWidgets('the swapped-away banner says what happened', (tester) async {
    useSurface(tester);
    await tester.pumpWidget(
      arsbTestApp(
        const SwapAwayBanner(
          notice: SwapAwayNotice(rideId: 'r', riderFirstName: 'Priya'),
        ),
      ),
    );
    expect(find.text('Your rider got into another Riden car'), findsOneWidget);
    expect(
      find.text(
        'Priya\'s trip moved to another driver. No effect on your rating.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('cancel'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
  });
}
