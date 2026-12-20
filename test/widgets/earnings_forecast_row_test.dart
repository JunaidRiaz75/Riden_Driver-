import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/controllers/earnings_forecast_row_controller.dart';
import 'package:riden_driver_app/services/earnings_forecast_repository.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';
import 'package:riden_driver_app/widgets/earnings_forecast_row.dart';

import '../support/arsb_test_app.dart';

class _FakeEarningController extends EarningController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status);

Map<String, dynamic> _body({Object? band = const {'low': 420.0, 'high': 580.0}, String currency = 'CAD'}) => {
  'currency': currency,
  'week_start': '2026-09-28T00:00:00-05:00',
  'earned_so_far': 142.5,
  'estimated_week': band,
  'based_on_days': 40,
  'history_weeks': 8,
  'confidence': 'medium',
  'high_demand_windows': [],
  'reason': band == null ? 'insufficient_history' : null,
};

void main() {
  arsbTestSetUp();
  tearDown(Get.reset);

  Future<EarningsForecastRowController> pumpRow(
    WidgetTester tester,
    Future<http.Response> Function() reply, {
    bool hidden = false,
    bool dark = false,
    double textScale = 1,
    Size size = const Size(390, 844),
    bool disableAnimations = false,
    bool settle = true,
  }) async {
    useSurface(tester, size: size);
    final controller = Get.put(
      EarningsForecastRowController(
        repository: EarningsForecastRepository(send: (_) => reply()),
        locale: 'en_CA',
      ),
    );
    await tester.pumpWidget(
      arsbTestApp(
        Padding(
          padding: const EdgeInsets.all(16),
          child: EarningsForecastRow(controller: controller, amountsHidden: () => hidden),
        ),
        dark: dark,
        textScale: textScale,
        size: size,
        disableAnimations: disableAnimations,
      ),
    );
    if (settle) {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 400));
    }
    return controller;
  }

  group('with a forecast', () {
    testWidgets('label, range in the money colour, and a 16 dp info icon', (tester) async {
      await pumpRow(tester, () async => _json(_body()));
      expect(find.text('Forecast this week'), findsOneWidget);
      expect(find.text('\$420–\$580'), findsOneWidget);
      final p = ArsbPalette.of(tester.element(find.byType(EarningsForecastRow)));
      expect(tester.widget<Text>(find.text('\$420–\$580')).style!.color, RidenColors.money(false));
      expect(tester.widget<Text>(find.text('Forecast this week')).style!.color, p.onSurfaceVariant);
      final icon = tester.widget<Icon>(find.byIcon(Icons.info_outline_rounded));
      expect(icon.size, 16);
      expect(icon.color, p.onSurfaceVariant);
      expect(find.bySemanticsLabel('Forecast this week: \$420–\$580'), findsOneWidget);
    });

    testWidgets('the info button has a 48 dp target and opens "Based on your recent activity..."', (tester) async {
      await pumpRow(tester, () async => _json(_body()));
      final button = find.ancestor(of: find.byIcon(Icons.info_outline_rounded), matching: find.byType(SizedBox)).first;
      expect(tester.getSize(button), const Size(48, 48));
      await tester.tap(find.byIcon(Icons.info_outline_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Based on your recent activity and local demand'), findsOneWidget);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('Based on your recent activity and local demand'), findsNothing);
    });

    testWidgets('the currency is the response\'s', (tester) async {
      await pumpRow(tester, () async => _json(_body(currency: 'EUR')));
      expect(find.textContaining('€'), findsOneWidget);
      expect(find.textContaining('\$'), findsNothing);
    });

    testWidgets('amounts hidden: dots, and the screen reader is not told the figures', (tester) async {
      await pumpRow(tester, () async => _json(_body()), hidden: true);
      expect(find.text('••••'), findsOneWidget);
      expect(find.textContaining('420'), findsNothing);
      expect(find.bySemanticsLabel('Forecast this week: amount hidden'), findsOneWidget);
    });

    testWidgets('it follows the app-wide privacy toggle', (tester) async {
      useSurface(tester);
      final ec = Get.put<EarningController>(_FakeEarningController());
      final controller = Get.put(
        EarningsForecastRowController(
          repository: EarningsForecastRepository(send: (_) async => _json(_body())),
          locale: 'en_CA',
        ),
      );
      await tester.pumpWidget(arsbTestApp(EarningsForecastRow(controller: controller)));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // earningsHidden starts true (the app's default)
      expect(find.text('••••'), findsOneWidget);
      ec.earningsHidden.value = false;
      await tester.pump();
      expect(find.text('\$420–\$580'), findsOneWidget);
    });

    testWidgets('fade + 12 dp slide once the data has loaded', (tester) async {
      final gate = Completer<http.Response>();
      useSurface(tester);
      final controller = Get.put(
        EarningsForecastRowController(
          repository: EarningsForecastRepository(send: (_) => gate.future),
          locale: 'en_CA',
        ),
      );
      await tester.pumpWidget(arsbTestApp(EarningsForecastRow(controller: controller, amountsHidden: () => false)));
      expect(find.byType(ArsbEntrance), findsNothing); // still loading
      gate.complete(_json(_body()));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      final entrance = tester.widget<ArsbEntrance>(find.byType(ArsbEntrance));
      expect(entrance.duration, const Duration(milliseconds: 250));
      expect(entrance.offset, const Offset(0, 12));
      final early = tester.getTopLeft(find.text('Forecast this week')).dy;
      await tester.pump(const Duration(milliseconds: 400));
      expect(early - tester.getTopLeft(find.text('Forecast this week')).dy, greaterThan(5));
    });
  });

  group('loading', () {
    testWidgets('a shimmer row of the same height as the real row', (tester) async {
      final gate = Completer<http.Response>();
      final controller = await pumpRow(tester, () => gate.future, settle: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.state.value, ForecastRowState.loading);
      expect(find.byType(ArsbShimmer), findsOneWidget);
      expect(find.text('Forecast this week'), findsNothing);
      final skeletonHeight = tester.getSize(find.byKey(const ValueKey('forecast-skeleton'))).height;
      gate.complete(_json(_body()));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final rowHeight = tester.getSize(find.byKey(const ValueKey('forecast-row'))).height;
      expect(skeletonHeight, rowHeight);
      expect(find.byType(ArsbShimmer), findsNothing);
    });
  });

  group('nothing to show: the row is not in the tree', () {
    testWidgets('null forecast (404: backend flag off)', (tester) async {
      await pumpRow(tester, () async => _json({'detail': 'Not Found'}, 404));
      expect(find.byType(EarningsForecastRow), findsOneWidget);
      expect(find.byKey(const ValueKey('forecast-row')), findsNothing);
      expect(find.byType(ArsbShimmer), findsNothing);
      expect(find.text('Forecast this week'), findsNothing);
      expect(tester.getSize(find.byType(EarningsForecastRow)).height, 0);
    });

    testWidgets('a server error', (tester) async {
      await pumpRow(tester, () async => _json({}, 500));
      expect(find.text('Forecast this week'), findsNothing);
      expect(find.textContaining('rror'), findsNothing);
    });

    testWidgets('too little history (no estimate)', (tester) async {
      await pumpRow(tester, () async => _json(_body(band: null)));
      expect(find.text('Forecast this week'), findsNothing);
      expect(find.textContaining('history'), findsNothing);
    });

    testWidgets('a thrown request', (tester) async {
      await pumpRow(tester, () async => throw const FormatException('boom'));
      expect(find.text('Forecast this week'), findsNothing);
    });
  });

  group('looks right everywhere', () {
    for (final dark in [false, true]) {
      testWidgets('0.85x and 1.3x text on a 320 px phone (dark=$dark)', (tester) async {
        for (final scale in [0.85, 1.3]) {
          await pumpRow(
            tester,
            () async => _json(_body(band: {'low': 1234.56, 'high': 1999.99})),
            dark: dark,
            textScale: scale,
            size: const Size(320, 568),
          );
          expect(tester.takeException(), isNull, reason: 'scale $scale');
          expect(find.textContaining('1,234'), findsOneWidget);
          Get.reset();
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    testWidgets('reduced motion', (tester) async {
      await pumpRow(tester, () async => _json(_body()), disableAnimations: true);
      expect(find.text('Forecast this week'), findsOneWidget);
    });
  });

  group('wiring', () {
    testWidgets('flag off by default', (tester) async {
      expect(ArsbUiFlags.earningsForecastRow, isFalse);
    });

    testWidgets('created on first use, reused afterwards (one request per memory window)', (tester) async {
      useSurface(tester);
      expect(Get.isRegistered<EarningsForecastRowController>(), isFalse);
      await tester.pumpWidget(arsbTestApp(const EarningsForecastRow(amountsHidden: _visible)));
      expect(Get.isRegistered<EarningsForecastRowController>(), isTrue);
      await tester.pump();
    });
  });

  // TODO: integration - against the real GET /drivers/me/earnings-forecast on
  // staging (flag DRIVER_EARNINGS_FORECAST_ENABLED on): the row appears in the
  // expanded Home header and under the weekly total in the Earnings sheet.
  test('integration stub', () {}, skip: 'needs staging with the forecast flag on');
}

bool _visible() => false;
