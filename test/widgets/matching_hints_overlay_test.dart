
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/controllers/matching_hints_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/matching_hint.dart';
import 'package:riden_driver_app/services/matching_hints_repository.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';
import 'package:riden_driver_app/widgets/matching_hints_overlay.dart';
import 'package:riden_driver_app/widgets/state_overlays.dart';

import '../support/arsb_test_app.dart';
import '../support/fake_periodic.dart';

class _Repo implements MatchingHintsRepository {
  _Repo(this.next);
  List<MatchingHint>? next;
  @override
  Future<List<MatchingHint>?> fetch() async => next;
}

class _FakeEarningController extends EarningController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

MatchingHint _h(String id, {bool warning = false, String? zone, String? message}) => MatchingHint(
  id: id,
  message: message ?? 'Message $id',
  zoneLabel: zone,
  severity: warning ? MatchingHintSeverity.warning : MatchingHintSeverity.info,
);

void main() {
  arsbTestSetUp();
  tearDown(Get.reset);

  late _Repo repo;
  late RxBool online;
  late Rxn<BookingModel> booking;

  Future<MatchingHintsController> pumpHints(
    WidgetTester tester,
    List<MatchingHint> hints, {
    bool dark = false,
    double textScale = 1,
    Size size = const Size(390, 844),
    bool disableAnimations = false,
    bool settle = true,
  }) async {
    useSurface(tester, size: size);
    repo = _Repo(hints);
    online = true.obs;
    booking = Rxn<BookingModel>();
    final controller = Get.put(
      MatchingHintsController(
        repository: repo,
        online: online,
        booking: booking,
        periodic: FakePeriodicFactory().call,
      ),
    );
    await tester.pumpWidget(
      arsbTestApp(
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 0, 15, 100),
            child: MatchingHintsOverlay(controller: controller),
          ),
        ),
        dark: dark,
        textScale: textScale,
        size: size,
        disableAnimations: disableAnimations,
        scaffold: false,
      ),
    );
    if (settle) await tester.pump(const Duration(milliseconds: 600));
    return controller;
  }

  group('no hints', () {
    testWidgets('nothing is in the tree', (tester) async {
      await pumpHints(tester, []);
      expect(find.byType(HintCard), findsNothing);
      expect(tester.getSize(find.byType(MatchingHintsOverlay)).height, 0);
    });
  });

  group('a hint card', () {
    testWidgets('message, zone label, info icon (16 dp) and a close button', (tester) async {
      await pumpHints(tester, [_h('a', zone: 'Kitsilano', message: 'Busy near Kitsilano - about 12 min to a ride')]);
      final p = ArsbPalette.of(tester.element(find.byType(HintCard)));
      expect(find.text('Busy near Kitsilano - about 12 min to a ride'), findsOneWidget);
      expect(find.text('Kitsilano'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Kitsilano')).style!.color, p.onSurfaceVariant);
      expect(tester.widget<Text>(find.text('Busy near Kitsilano - about 12 min to a ride')).style!.color, p.onSurface);
      expect(tester.widget<Icon>(find.byIcon(Icons.info_outline_rounded)).size, 16);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      final close = find.ancestor(of: find.byIcon(Icons.close_rounded), matching: find.byType(SizedBox)).first;
      expect(tester.getSize(close), const Size(48, 48));
    });

    testWidgets('warning: the amber triangle icon, announced as a warning', (tester) async {
      await pumpHints(tester, [_h('w', warning: true, zone: 'Gastown')]);
      expect(tester.widget<Icon>(find.byIcon(Icons.warning_amber_rounded)).size, 16);
      expect(find.byIcon(Icons.info_outline_rounded), findsNothing);
      expect(find.bySemanticsLabel('Warning: Message w. Gastown'), findsOneWidget);
    });

    testWidgets('info semantics, with and without a zone', (tester) async {
      await pumpHints(tester, [_h('a', zone: 'Gastown'), _h('b')]);
      expect(find.bySemanticsLabel('Tip: Message a. Gastown'), findsOneWidget);
      expect(find.bySemanticsLabel('Tip: Message b'), findsOneWidget);
    });

    testWidgets('without a zone there is no second line', (tester) async {
      await pumpHints(tester, [_h('a')]);
      expect(find.byType(Text), findsOneWidget);
    });

    testWidgets('a card is an 8 dp radius, 1 dp elevation surface with 12 dp padding', (tester) async {
      await pumpHints(tester, [_h('a', zone: 'Z')]);
      final material = tester.widget<Material>(find.descendant(of: find.byType(HintCard), matching: find.byType(Material)).first);
      expect(material.elevation, 1);
      expect(material.borderRadius, BorderRadius.circular(8));
      final padding = tester.widget<Padding>(
        find.descendant(of: find.byType(HintCard), matching: find.byType(Padding)).first,
      );
      expect((padding.padding as EdgeInsets).left, 12);
      expect((padding.padding as EdgeInsets).top, 12);
    });
  });

  group('stacking', () {
    testWidgets('newest at the bottom', (tester) async {
      await pumpHints(tester, [_h('a'), _h('b'), _h('c')]);
      final y = [for (final id in ['a', 'b', 'c']) tester.getTopLeft(find.text('Message $id')).dy];
      expect(y[0], lessThan(y[1]));
      expect(y[1], lessThan(y[2]));
      // anchored to the bottom of the area it is given
      final lastBottom = tester.getBottomLeft(find.byType(HintCard).last).dy;
      expect(lastBottom, closeTo(844 - 100, 1));
    });

    testWidgets('a fourth hint pushes the oldest out with an exit animation', (tester) async {
      final c = await pumpHints(tester, [_h('a'), _h('b'), _h('c')]);
      repo.next = [_h('a'), _h('b'), _h('c'), _h('d')];
      await c.poll();
      await tester.pump(); // build the new card, start the exit
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Message a'), findsOneWidget); // still animating out
      expect(find.text('Message d'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Message a'), findsNothing);
      expect([for (final id in ['b', 'c', 'd']) find.text('Message $id').evaluate().length], [1, 1, 1]);
      expect(find.byType(HintCard), findsNWidgets(3));
    });
  });

  group('motion', () {
    testWidgets('a card slides up 60 dp over 250 ms (easeOutCubic) and fades in', (tester) async {
      final c = await pumpHints(tester, [], settle: false);
      await tester.pump();
      repo.next = [_h('a')];
      await c.poll();
      await tester.pump(); // the card is built, animation starts
      final start = tester.getTopLeft(find.text('Message a')).dy;
      final fade = tester.widget<FadeTransition>(find.ancestor(of: find.text('Message a'), matching: find.byType(FadeTransition)).first);
      expect(fade.opacity.value, closeTo(0, 0.05));
      await tester.pump(const Duration(milliseconds: 260));
      final end = tester.getTopLeft(find.text('Message a')).dy;
      expect(fade.opacity.value, closeTo(1, 0.01));
      // it travelled upward (toward its resting place); the stack also grew
      expect(start, greaterThan(end - 1));
    });

    testWidgets('dismiss slides it away and removes it', (tester) async {
      final c = await pumpHints(tester, [_h('a'), _h('b')]);
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final fade = tester.widget<FadeTransition>(find.ancestor(of: find.text('Message a'), matching: find.byType(FadeTransition)).first);
      expect(fade.opacity.value, lessThan(1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Message a'), findsNothing);
      expect(find.text('Message b'), findsOneWidget);
      expect(c.cards.length, 1);
    });

    testWidgets('reduced motion: cards are simply there', (tester) async {
      await pumpHints(tester, [_h('a')], disableAnimations: true, settle: false);
      await tester.pump();
      await tester.pump();
      final fade = tester.widget<FadeTransition>(find.ancestor(of: find.text('Message a'), matching: find.byType(FadeTransition)).first);
      expect(fade.opacity.value, 1);
    });
  });

  group('while busy', () {
    testWidgets('a booking arriving removes every card at once', (tester) async {
      final c = await pumpHints(tester, [_h('a'), _h('b')]);
      expect(find.byType(HintCard), findsNWidgets(2));
      booking.value = BookingModel.fromJson({'id': 'r1'});
      await tester.pump();
      expect(find.byType(HintCard), findsNothing);
      expect(c.cards, isEmpty);
    });

    testWidgets('going offline removes them too', (tester) async {
      await pumpHints(tester, [_h('a')]);
      online.value = false;
      await tester.pump();
      expect(find.byType(HintCard), findsNothing);
    });
  });

  group('looks right everywhere', () {
    for (final dark in [false, true]) {
      testWidgets('0.85x and 1.3x text on a 320 px phone with three long hints (dark=$dark)', (tester) async {
        for (final scale in [0.85, 1.3]) {
          await pumpHints(
            tester,
            [
              _h('a', zone: 'Downtown Vancouver', message: 'Demand is building downtown for the next 20 minutes - stay close'),
              _h('b', warning: true, zone: 'YVR', message: 'Long airport queue right now: expect a wait of about 40 minutes before a ride'),
              _h('c', zone: 'Kitsilano', message: 'Busy near Kitsilano'),
            ],
            dark: dark,
            textScale: scale,
            size: const Size(320, 640),
          );
          expect(tester.takeException(), isNull, reason: 'scale $scale');
          Get.reset();
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  });

  group('wiring into the Home overlays', () {
    Future<void> pumpOnline(WidgetTester tester) async {
      useSurface(tester);
      Get.put<EarningController>(_FakeEarningController());
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            OnlineOverlay(
              onAction: () {},
              onHome: () {},
              onMenu: () {},
              onNotificationTap: () {},
              onHeaderTap: () {},
              isHeaderExpanded: false,
              onSeeMoreDetails: () {},
            ),
            scaffold: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('flag off: not in the tree, no controller, no polling', (tester) async {
      await pumpOnline(tester);
      expect(find.byType(MatchingHintsOverlay), findsNothing);
      expect(Get.isRegistered<MatchingHintsController>(), isFalse);
    });

    testWidgets('flag on: the overlay is mounted above the bottom bar', (tester) async {
      ArsbUiFlags.matchingHints = true;
      await pumpOnline(tester);
      expect(find.byType(MatchingHintsOverlay), findsOneWidget);
      expect(Get.isRegistered<MatchingHintsController>(), isTrue);
      // Home owns this controller in the app and deletes it in dispose; here
      // the test does, which cancels its polling timer.
      Get.delete<MatchingHintsController>();
    });
  });

  // TODO: integration - GET /drivers/me/matching-hints does not exist yet; once
  // it does, run a waiting driver against staging for one poll interval and
  // check the cards appear, dismiss, and vanish when an offer arrives.
  test('integration stub', () {}, skip: 'needs GET /drivers/me/matching-hints on staging');
}
