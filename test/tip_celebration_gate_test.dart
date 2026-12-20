// The "You got a tip!" screen ships dark (FeatureFlags.tipCelebration). With
// the flag off a tip push behaves exactly as it always did (a snackbar when it
// arrives in the foreground, the figures refreshed and nothing shown for a tap
// or a cold start); with it on the push opens the celebration.

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/services/notification_router.dart';

RemoteMessage tipPush({String amount = '5.00', String rideId = 'tip-ride'}) => RemoteMessage(
      data: {'type': 'tip_received', 'amount': amount, 'currency': 'CAD', 'ride_id': rideId},
    );

Future<void> openApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ScreenUtilInit(
    designSize: const Size(390, 844),
    builder: (context, child) => GetMaterialApp(
      theme: ThemeData.dark(),
      home: const Scaffold(body: Center(child: Text('home'))),
    ),
  ));
}

/// Lets the transition, the 3 s snackbar and the 10 s auto-close all finish so
/// no timer is left pending when the test ends.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(seconds: 4));
  }
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  const celebration = 'You got a tip!';
  const legacyTitle = '🎉 +C\$5.00 tip received!';

  tearDown(() {
    FeatureFlags.resetForTests();
    Get.reset();
  });

  group('flag off (the default)', () {
    testWidgets('a foreground tip push shows the snackbar, never the screen', (tester) async {
      await openApp(tester);
      expect(NotificationRouter.handle(tipPush()), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(legacyTitle), findsOneWidget);
      expect(find.text(celebration), findsNothing);
      await settle(tester);
    });

    testWidgets('a tap on the notification while the app is open still gets the snackbar', (tester) async {
      await openApp(tester);
      expect(NotificationRouter.handle(tipPush(rideId: 'opened'), opened: true), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(legacyTitle), findsOneWidget);
      expect(find.text(celebration), findsNothing);
      await settle(tester);
    });

    testWidgets('a cold-start tip shows nothing (the driver already read it)', (tester) async {
      await openApp(tester);
      expect(NotificationRouter.handle(tipPush(rideId: 'cold'), coldStart: true), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(legacyTitle), findsNothing);
      expect(find.text(celebration), findsNothing);
      await settle(tester);
    });

    testWidgets('opening it from the bell shows nothing either', (tester) async {
      await openApp(tester);
      expect(NotificationRouter.openFromData(tipPush(rideId: 'bell').data), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(legacyTitle), findsNothing);
      expect(find.text(celebration), findsNothing);
      await settle(tester);
    });

    testWidgets('a tip with no usable amount echoes the raw text, as before', (tester) async {
      await openApp(tester);
      NotificationRouter.handle(tipPush(amount: 'lots', rideId: 'junk'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('🎉 +lots tip received!'), findsOneWidget);
      await settle(tester);
    });
  });

  group('flag on', () {
    setUp(() => FeatureFlags.tipCelebration = true);

    testWidgets('a foreground tip push opens the celebration with the amount', (tester) async {
      await openApp(tester);
      expect(NotificationRouter.handle(tipPush(rideId: 'fg')), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(celebration), findsOneWidget);
      expect(find.byKey(const Key('tip-amount')), findsOneWidget);
      expect(find.text(legacyTitle), findsNothing);
      await tester.tap(find.text('Done'));
      await settle(tester);
    });

    testWidgets('a tap and a cold start both open it', (tester) async {
      await openApp(tester);
      NotificationRouter.handle(tipPush(rideId: 'tap'), opened: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(celebration), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pump(const Duration(milliseconds: 600));

      NotificationRouter.handle(tipPush(rideId: 'cold'), coldStart: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(celebration), findsOneWidget);
      await tester.tap(find.text('Done'));
      await settle(tester);
    });

    testWidgets('opening it from the bell opens it', (tester) async {
      await openApp(tester);
      expect(NotificationRouter.openFromData(tipPush(rideId: 'bell2').data), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(celebration), findsOneWidget);
      await tester.tap(find.text('Done'));
      await settle(tester);
    });
  });
}
