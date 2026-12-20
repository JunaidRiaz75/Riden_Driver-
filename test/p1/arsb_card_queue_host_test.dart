// Phase 1 item 5: how the queue looks. One card, the others as stacked edges
// with a "+N waiting" hint; the ARSB signature (citron bar, mono eyebrow) on
// ARSB cards; swipe to dismiss; a ride request is drawn by Home, not here.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/widgets/arsb_card_queue_host.dart';

import '../support/arsb_test_app.dart';

void main() {
  arsbTestSetUp();

  late ArsbCardQueue q;
  setUp(() => q = ArsbCardQueue(haptic: (_) {}));
  tearDown(() => q.dispose());

  Future<void> pumpHost(
    WidgetTester tester, {
    bool disableAnimations = false,
  }) async {
    useSurface(tester);
    await tester.pumpWidget(
      arsbTestApp(
        Scaffold(
          body: Stack(
            children: [
              const SizedBox.expand(),
              ArsbCardQueueHost(queue: q),
            ],
          ),
        ),
        scaffold: false,
        disableAnimations: disableAnimations,
      ),
    );
    await tester.pump();
  }

  ArsbCard thrust(String id, {int? n}) => ArsbCard(
    id: id,
    kind: ArsbCardKind.thrust,
    eyebrow: 'ARSB · Thrust alert',
    title: 'Thrust near Rogers Arena $id',
    body: '6 min away',
    actions: [
      ArsbCardAction(label: 'Dismiss', onPressed: () {}),
      ArsbCardAction(label: 'Navigate', onPressed: () {}, primary: true),
    ],
  );

  testWidgets('an empty queue draws nothing', (tester) async {
    await pumpHost(tester);
    expect(find.byType(Dismissible), findsNothing);
    expect(find.byKey(const Key('arsb-citron-bar')), findsNothing);
  });

  testWidgets('one card shows with the ARSB signature and its actions',
      (tester) async {
    q.submit(thrust('a'));
    await pumpHost(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Thrust near Rogers Arena a'), findsOneWidget);
    expect(find.byKey(const Key('arsb-citron-bar')), findsOneWidget);
    expect(find.text('ARSB · THRUST ALERT'), findsOneWidget);
    expect(find.text('Navigate'), findsOneWidget);
    expect(find.byKey(const Key('arsb-waiting-count')), findsNothing);
  });

  testWidgets('never stacks: two cards show one, with +1 waiting',
      (tester) async {
    q
      ..submit(thrust('a'))
      ..submit(
        const ArsbCard(
          id: 'b',
          kind: ArsbCardKind.brief,
          eyebrow: 'ARSB · shift brief',
          title: 'Good evening',
        ),
      );
    await pumpHost(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('arsb-citron-bar')), findsOneWidget);
    expect(find.text('Thrust near Rogers Arena a'), findsOneWidget);
    expect(find.text('Good evening'), findsNothing);
    expect(find.text('+1 waiting'), findsOneWidget);
  });

  testWidgets('a higher-priority card takes over the one slot',
      (tester) async {
    q.submit(thrust('a'));
    await pumpHost(tester);
    q.submit(
      const ArsbCard(
        id: 'x',
        kind: ArsbCardKind.anomaly,
        eyebrow: 'ARSB · safety check',
        title: 'Unexpected stop · 3 min',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Unexpected stop · 3 min'), findsOneWidget);
    expect(find.text('Thrust near Rogers Arena a'), findsNothing);
    expect(find.byKey(const Key('arsb-citron-bar')), findsOneWidget);
    expect(find.text('+1 waiting'), findsOneWidget);
  });

  testWidgets('swiping the card away dismisses it and shows the next',
      (tester) async {
    q
      ..submit(thrust('a'))
      ..submit(thrust('b'));
    await pumpHost(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Thrust near Rogers Arena a'), findsOneWidget);
    await tester.fling(find.byType(Dismissible), const Offset(600, 0), 1500);
    await tester.pumpAndSettle();
    expect(q.contains('a'), isFalse);
    expect(find.text('Thrust near Rogers Arena b'), findsOneWidget);
    expect(find.text('+1 waiting'), findsNothing);
  });

  testWidgets('a Thrust alert can carry its multiplier ring', (tester) async {
    q.submit(
      const ArsbCard(
        id: 't',
        kind: ArsbCardKind.thrust,
        eyebrow: 'ARSB · Thrust alert',
        title: 'Thrust near Rogers Arena',
        badge: 'x1.8',
      ),
    );
    await pumpHost(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('arsb-card-badge')), findsOneWidget);
    expect(find.text('x1.8'), findsOneWidget);
  });

  testWidgets('a card that is not swipeable has no Dismissible',
      (tester) async {
    q.submit(
      ArsbCard(
        id: 'p',
        kind: ArsbCardKind.tripPrompt,
        eyebrow: 'ARSB · at destination',
        swipeDismissible: false,
        builder: (_) => const Text('At destination?'),
      ),
    );
    await pumpHost(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('At destination?'), findsOneWidget);
    expect(find.byType(Dismissible), findsNothing);
  });

  testWidgets('a ride request at the front is drawn by Home: the host only '
      'adds the +N waiting hint', (tester) async {
    q
      ..submit(const ArsbCard(id: 'request:1', kind: ArsbCardKind.request))
      ..submit(thrust('t'));
    await pumpHost(tester);
    expect(find.byType(Dismissible), findsNothing);
    expect(find.byKey(const Key('arsb-citron-bar')), findsNothing);
    expect(find.byKey(const Key('arsb-waiting-hint')), findsOneWidget);
    expect(find.text('+1 waiting'), findsOneWidget);
  });

  testWidgets('a lone ride request shows nothing from the host',
      (tester) async {
    q.submit(const ArsbCard(id: 'request:1', kind: ArsbCardKind.request));
    await pumpHost(tester);
    expect(find.byKey(const Key('arsb-waiting-hint')), findsNothing);
    expect(find.byType(Dismissible), findsNothing);
  });

  testWidgets('reduced motion: the card is simply there', (tester) async {
    q.submit(thrust('a'));
    await pumpHost(tester, disableAnimations: true);
    expect(find.text('Thrust near Rogers Arena a'), findsOneWidget);
  });

  testWidgets('the card does not hide the screen behind it', (tester) async {
    var taps = 0;
    useSurface(tester);
    q.submit(thrust('a'));
    await tester.pumpWidget(
      arsbTestApp(
        Scaffold(
          body: Stack(
            children: [
              Positioned(
                top: 20,
                left: 20,
                child: GestureDetector(
                  onTap: () => taps++,
                  child: const SizedBox(width: 80, height: 40, child: Text('map')),
                ),
              ),
              ArsbCardQueueHost(queue: q),
            ],
          ),
        ),
        scaffold: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('map'));
    expect(taps, 1, reason: 'touches outside the card reach the map');
  });
}
