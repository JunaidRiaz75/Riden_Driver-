import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/tip_received.dart';
import 'package:riden_driver_app/screens/earnings/tip_received_screen.dart';

/// A phone-sized screen, so layouts are checked at the size drivers use.
void usePhoneSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Widget app(Widget home) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, child) => GetMaterialApp(theme: ThemeData.dark(), home: home),
    );

TipReceived tip({String amount = '5.00', String rideId = 'r1', String currency = 'CAD'}) =>
    TipReceived.fromData({'type': 'tip_received', 'amount': amount, 'ride_id': rideId, 'currency': currency});

void main() {
  tearDown(() async {
    Get.reset();
  });

  // ─────────────────────────── tip screen ───────────────────────────────────
  group('TipReceivedScreen', () {
    Future<void> open(
      WidgetTester tester,
      TipReceived t, {
      Duration autoDismiss = TipReceivedScreen.defaultAutoDismiss,
    }) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(app(Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => TipReceivedScreen(tip: t, autoDismiss: autoDismiss, playSound: false),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    final amountFinder = find.byKey(const Key('tip-amount'));

    testWidgets('celebrates with the amount big and a thank-you', (tester) async {
      await open(tester, tip(amount: '5.00'));
      expect(tester.widget<Text>(amountFinder).data, 'C\$5.00');
      expect(find.text('You got a tip!'), findsOneWidget);
      expect(find.text('CAD'), findsOneWidget);
      expect(find.textContaining('Thank you for a great ride'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('the amount is always two decimals', (tester) async {
      await open(tester, tip(amount: '12.5'));
      expect(tester.widget<Text>(amountFinder).data, 'C\$12.50');
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('a tip with no usable amount still thanks the driver', (tester) async {
      await open(tester, tip(amount: 'garbage'));
      expect(amountFinder, findsNothing);
      expect(find.text('You received a tip!'), findsOneWidget);
      expect(find.textContaining('Thank you for a great ride'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('closes itself after 10 seconds', (tester) async {
      await open(tester, tip());
      await tester.pump(const Duration(seconds: 9));
      expect(amountFinder, findsOneWidget, reason: 'still up at ~9.4 s');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 500));
      expect(amountFinder, findsNothing, reason: 'gone after 10 s');
      expect(find.text('open'), findsOneWidget, reason: 'back where they were');
    });

    testWidgets('the auto-dismiss time is configurable', (tester) async {
      await open(tester, tip(), autoDismiss: const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 2));
      expect(amountFinder, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 500));
      expect(amountFinder, findsNothing);
    });

    testWidgets('Done closes it at once and cancels the timer', (tester) async {
      await open(tester, tip());
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(amountFinder, findsNothing);
      // The test framework fails if the 10 s timer were still pending here.
    });

    testWidgets('a manual close then the old deadline does nothing more', (tester) async {
      await open(tester, tip());
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(seconds: 12));
      expect(tester.takeException(), isNull);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('closing only itself: a screen pushed on top stays', (tester) async {
      await open(tester, tip());
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      navigator.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('incoming call'))),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // The tip's 10 s is up while the call screen is on top.
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('incoming call'), findsOneWidget, reason: 'the call screen was not popped');
      expect(amountFinder, findsNothing, reason: 'the tip route is gone');
      expect(find.byKey(const Key('tip-amount'), skipOffstage: false), findsNothing);
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('leaving the screen any other way also cancels the timer', (tester) async {
      await open(tester, tip());
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(amountFinder, findsNothing);
      // (no pending timer assertion at the end of the test)
    });

    testWidgets('fits a small phone without overflowing', (tester) async {
      tester.view.physicalSize = const Size(320 * 2, 568 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => TipReceivedScreen(tip: tip(amount: '20'), playSound: false),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    });
  });
}
