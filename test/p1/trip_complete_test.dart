// Phase 1 item 6: "Trip complete" (design preview, screen 07): net earnings
// count up 0 -> value over 600 ms in DM Mono, a tip line if any, then today's
// total ticks up; and the persistent "TODAY" ticker on the online map header.
// Only the driver's own money is ever shown.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/widgets/state_overlays.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/models/trip_summary.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/utils/money_format.dart';
import 'package:riden_driver_app/widgets/count_up_text.dart';
import 'package:riden_driver_app/widgets/online_header.dart';
import 'package:riden_driver_app/widgets/trip_complete_sheet.dart';

import '../support/arsb_test_app.dart';

/// The real controller needs the whole auth stack to boot.
class _FakeEarningController extends EarningController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

String money(double v) => formatMoneyWith(v, r'C$');

/// The [Text] inside the widget keyed [key] (a CountUpText).
Text textIn(WidgetTester t, String key) => t.widget<Text>(
  find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)),
);

Text netText(WidgetTester t) => textIn(t, 'trip-complete-net');

void main() {
  arsbTestSetUp();
  tearDown(FeatureFlags.resetForTests);

  group('CountUpText', () {
    Future<void> pump(
      WidgetTester tester,
      double value, {
      double from = 0,
      bool reduced = false,
    }) => tester.pumpWidget(
      arsbTestApp(
        CountUpText(
          key: const Key('c'),
          value: value,
          from: from,
          format: money,
          style: const TextStyle(),
        ),
        disableAnimations: reduced,
      ),
    );

    String shown(WidgetTester t) => t.widget<Text>(find.byType(Text)).data!;

    testWidgets('counts from 0 to the value over 600 ms', (tester) async {
      await pump(tester, 24.60);
      expect(shown(tester), r'C$0.00');
      await tester.pump(const Duration(milliseconds: 300));
      final mid = double.parse(shown(tester).substring(2));
      expect(mid, greaterThan(0));
      expect(mid, lessThan(24.60));
      await tester.pump(const Duration(milliseconds: 300));
      expect(shown(tester), r'C$24.60');
      await tester.pump(const Duration(seconds: 1));
      expect(shown(tester), r'C$24.60', reason: 'and stays');
    });

    testWidgets('ease-out: more than half the way by the halfway time',
        (tester) async {
      await pump(tester, 100);
      await tester.pump(const Duration(milliseconds: 300));
      expect(double.parse(shown(tester).substring(2)), greaterThan(50));
    });

    testWidgets('a new value counts on from where it is', (tester) async {
      await pump(tester, 10, from: 10);
      expect(shown(tester), r'C$10.00');
      await pump(tester, 20, from: 10);
      await tester.pump(const Duration(milliseconds: 300));
      final mid = double.parse(shown(tester).substring(2));
      expect(mid, greaterThan(10));
      expect(mid, lessThan(20));
      await tester.pump(const Duration(milliseconds: 400));
      expect(shown(tester), r'C$20.00');
    });

    testWidgets('reduced motion: the value, straight away', (tester) async {
      await pump(tester, 24.60, reduced: true);
      expect(shown(tester), r'C$24.60');
    });
  });

  group('TripCompleteSheet', () {
    Future<void> pump(
      WidgetTester tester, {
      double net = 24.60,
      double? tip = 5,
      double? tolls,
      double before = 57.83,
      double after = 87.43,
      bool reduced = false,
      VoidCallback? onFindNext,
      VoidCallback? onRate,
    }) async {
      useSurface(tester);
      await tester.pumpWidget(
        arsbTestApp(
          TripCompleteSheet(
            net: net,
            tip: tip,
            tolls: tolls,
            symbol: r'C$',
            todayBefore: before,
            todayAfter: after,
            passengerName: 'Marcus Lee',
            onFindNext: onFindNext ?? () {},
            onRate: onRate,
          ),
          scaffold: false,
          disableAnimations: reduced,
        ),
      );
    }

    testWidgets('net earnings count up from C\$0.00 to the value in 600 ms',
        (tester) async {
      await pump(tester);
      expect(netText(tester).data, r'C$0.00');
      expect(find.text('You earned'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      final mid = double.parse(netText(tester).data!.substring(2));
      expect(mid, inExclusiveRange(0, 24.60));
      await tester.pump(const Duration(milliseconds: 300));
      expect(netText(tester).data, r'C$24.60');
      await tester.pumpAndSettle();
    });

    testWidgets('tolls inside the earning get a caption, never a sum',
        (tester) async {
      await pump(tester, tolls: 2.5);
      expect(find.byKey(const Key('trip-complete-tolls')), findsOneWidget);
      expect(find.text(r'Includes C$2.50 tolls'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(netText(tester).data, r'C$24.60');
      await pump(tester, tolls: 0);
      expect(find.byKey(const Key('trip-complete-tolls')), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('the net is DM Mono, tabular, in the money orange',
        (tester) async {
      await pump(tester);
      final style = netText(tester).style!;
      expect(style.fontFamily, 'DM Mono');
      expect(style.fontFeatures, isNotEmpty);
      expect(style.fontSize, 56);
      expect(style.color, const Color(0xFFC2410C),
          reason: 'light theme money colour');
      await tester.pumpAndSettle();
    });

    testWidgets('then the tip line and today\'s total tick up',
        (tester) async {
      await pump(tester);
      // Before the reveal the tip line is transparent.
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        0,
      );
      await tester.pump(const Duration(milliseconds: 900));
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        1,
      );
      expect(find.text('Tip from Marcus'), findsOneWidget);
      expect(find.text(r'+C$5.00'), findsOneWidget);
      expect(find.text("Today's total"), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));
      expect(
        textIn(tester, 'trip-complete-today').data,
        r'C$87.43',
      );
      await tester.pumpAndSettle();
    });

    testWidgets('no tip, no tip line', (tester) async {
      await pump(tester, tip: null);
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.byKey(const Key('trip-complete-tip')), findsNothing);
      await pump(tester, tip: 0);
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.byKey(const Key('trip-complete-tip')), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('today\'s total follows the server when its figure lands',
        (tester) async {
      await pump(tester, after: 80);
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump(const Duration(milliseconds: 700));
      expect(
        textIn(tester, 'trip-complete-today').data,
        r'C$80.00',
      );
      await pump(tester, after: 90);
      await tester.pump(const Duration(milliseconds: 700));
      expect(
        textIn(tester, 'trip-complete-today').data,
        r'C$90.00',
      );
      await tester.pumpAndSettle();
    });

    testWidgets('reduced motion: everything is simply there', (tester) async {
      await pump(tester, reduced: true);
      expect(netText(tester).data, r'C$24.60');
      expect(find.text('Tip from Marcus'), findsOneWidget);
      expect(
        textIn(tester, 'trip-complete-today').data,
        r'C$87.43',
      );
    });

    testWidgets('never shows the passenger fare, a commission or a percentage',
        (tester) async {
      await pump(tester);
      await tester.pump(const Duration(seconds: 2));
      final all = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => (t.data ?? t.textSpan?.toPlainText() ?? '').toLowerCase())
          .join(' | ');
      for (final banned in ['fare', 'commission', '%', 'fee', 'gst']) {
        expect(all.contains(banned), isFalse, reason: banned);
      }
      await tester.pumpAndSettle();
    });

    testWidgets('Find next ride and Rate call back', (tester) async {
      var next = 0;
      var rate = 0;
      await pump(tester, onFindNext: () => next++, onRate: () => rate++);
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('Find next ride'));
      expect(next, 1);
      await tester.tap(find.text('Rate Marcus'));
      expect(rate, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('without onRate there is no Rate link', (tester) async {
      await pump(tester);
      expect(find.textContaining('Rate'), findsNothing);
      await tester.pumpAndSettle();
    });
  });

  group('TripSummary', () {
    test('the estimate is before + net + tip', () {
      expect(TripSummary.estimateAfter(57.83, 24.60, 5), closeTo(87.43, 1e-9));
      expect(TripSummary.estimateAfter(10, 5, null), 15);
      expect(TripSummary.estimateAfter(10, 5, 0), 15);
      expect(TripSummary.estimateAfter(10, 5, -2), 15);
    });

    test('withTodayAfter keeps everything else', () {
      const s = TripSummary(
        net: 1,
        symbol: r'C$',
        todayBefore: 2,
        todayAfter: 3,
        tip: 4,
        passengerName: 'P',
      );
      final t = s.withTodayAfter(9);
      expect(t.todayAfter, 9);
      expect([t.net, t.tip, t.todayBefore, t.passengerName], [1, 4, 2, 'P']);
    });
  });

  group('TODAY ticker (online header)', () {
    Future<void> pump(
      WidgetTester tester, {
      double value = 87.43,
      bool hidden = false,
      bool expanded = false,
      VoidCallback? onToggle,
      VoidCallback? onTap,
      VoidCallback? onSeeMoreDetails,
      bool reduced = false,
      Size size = const Size(390, 844),
    }) async {
      useSurface(tester, size: size);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            OnlineHeader(
              income: money(value),
              todayEarnings: money(value),
              ridesComplete: '3',
              earningsHidden: hidden,
              isExpanded: expanded,
              onToggleVisibility: onToggle,
              onTap: onTap,
              onSeeMoreDetails: onSeeMoreDetails,
              incomeValue: value,
              incomeFormat: money,
            ),
            disableAnimations: reduced,
            size: size,
          ),
        ),
      );
    }

    testWidgets('flag off: the pill is exactly what it was', (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('today-ticker')), findsNothing);
      expect(find.text('TODAY'), findsNothing);
      expect(find.text(r'C$87.43'), findsOneWidget);
    });

    testWidgets('earning badge stays within a narrow screen', (tester) async {
      await pump(tester, value: 123456789, size: const Size(180, 844));
      expect(tester.takeException(), isNull);

      FeatureFlags.todayTicker = true;
      await pump(tester, value: 123456789, size: const Size(180, 844));
      expect(tester.takeException(), isNull);
    });

    testWidgets('flag on: live dot, TODAY, the total in DM Mono',
        (tester) async {
      FeatureFlags.todayTicker = true;
      await pump(tester);
      expect(find.byKey(const Key('today-ticker')), findsOneWidget);
      expect(find.text('TODAY'), findsOneWidget);
      final value = textIn(tester, 'today-ticker-value');
      expect(value.data, r'C$87.43');
      expect(value.style!.fontFamily, 'DM Mono');
      expect(value.style!.fontFeatures, isNotEmpty);
    });

    testWidgets('flag on: counts up when a trip pays, no animation on first '
        'paint', (tester) async {
      FeatureFlags.todayTicker = true;
      await pump(tester, value: 57.83);
      expect(find.text(r'C$57.83'), findsOneWidget, reason: 'no count on open');
      await pump(tester, value: 87.43);
      await tester.pump(const Duration(milliseconds: 300));
      final mid = double.parse(
        textIn(tester, 'today-ticker-value').data!.substring(2),
      );
      expect(mid, inExclusiveRange(57.83, 87.43));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(r'C$87.43'), findsOneWidget);
    });

    testWidgets('flag on: the privacy mask still hides the amount and the eye '
        'still toggles', (tester) async {
      FeatureFlags.todayTicker = true;
      var toggles = 0;
      await pump(tester, hidden: true, onToggle: () => toggles++);
      expect(find.text('••••'), findsOneWidget);
      expect(find.text(r'C$87.43'), findsNothing);
      await tester.tap(find.byIcon(Icons.visibility_off_outlined));
      expect(toggles, 1);
    });

    testWidgets('expanded summary shows earnings and its actions', (
      tester,
    ) async {
      FeatureFlags.todayTicker = true;
      var closeCount = 0;
      var summaryCount = 0;
      await pump(
        tester,
        expanded: true,
        onTap: () => closeCount++,
        onSeeMoreDetails: () => summaryCount++,
      );
      expect(find.byKey(const Key('today-ticker')), findsNothing);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text(r'C$87.43'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('today-earnings-total')))
            .style!
            .color,
        RidenColors.money(false),
      );
      expect(find.text('3'), findsOneWidget); // the Trips today tile
      expect(find.text('View detail'), findsOneWidget);
      expect(find.text('Last trip'), findsOneWidget);
      expect(find.text('Weekly earnings'), findsOneWidget);
      expect(find.text('Trips today'), findsOneWidget);
      await tester.tap(find.text('View detail'));
      expect(summaryCount, 1);
      await tester.tap(find.byKey(const Key('close-earnings-summary')));
      expect(closeCount, 1);
    });

    testWidgets('reduced motion: updates immediately', (tester) async {
      FeatureFlags.todayTicker = true;
      await pump(tester, value: 10, reduced: true);
      await pump(tester, value: 20, reduced: true);
      await tester.pump();
      expect(find.text(r'C$20.00'), findsOneWidget);
    });
  });

  group('TODAY ticker through the real Home overlay', () {
    late _FakeEarningController ec;

    Future<void> pumpOnline(WidgetTester tester) async {
      useSurface(tester);
      ec = Get.put<EarningController>(_FakeEarningController())
          as _FakeEarningController;
      ec.currency.value = r'C$';
      ec.todayEarning.value = 87.43;
      ec.earningsHidden.value = false;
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

    tearDown(Get.reset);

    testWidgets('flag off: the header is what it always was', (tester) async {
      await pumpOnline(tester);
      expect(find.byKey(const Key('today-ticker')), findsNothing);
      expect(find.text(r'C$87.43'), findsOneWidget);
    });

    testWidgets('flag on: TODAY ticker, and it counts up when a trip pays',
        (tester) async {
      FeatureFlags.todayTicker = true;
      await pumpOnline(tester);
      expect(find.byKey(const Key('today-ticker')), findsOneWidget);
      expect(find.text(r'C$87.43'), findsOneWidget);
      ec.todayEarning.value = 117.03; // a C$29.60 trip lands
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final mid = double.parse(
        textIn(tester, 'today-ticker-value').data!.substring(2),
      );
      expect(mid, inExclusiveRange(87.43, 117.03));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(r'C$117.03'), findsOneWidget);
    });
  });
}
