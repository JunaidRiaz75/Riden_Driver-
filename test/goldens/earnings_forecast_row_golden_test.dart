import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/earnings_forecast_row_controller.dart';
import 'package:riden_driver_app/services/earnings_forecast_repository.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';
import 'package:riden_driver_app/widgets/earnings_forecast_row.dart';

import '../support/arsb_test_app.dart';

/// The earnings-forecast row, light and dark, in the three ways it reads: CAD,
/// another currency, and with amounts hidden. Regenerate with
///   flutter test --update-goldens test/goldens/earnings_forecast_row_golden_test.dart
void main() {
  arsbTestSetUp();
  tearDown(Get.reset);

  Map<String, dynamic> body(String currency, double low, double high) => {
    'currency': currency,
    'week_start': '2026-09-28T00:00:00-05:00',
    'earned_so_far': 142.5,
    'estimated_week': {'low': low, 'high': high},
    'based_on_days': 40,
    'history_weeks': 8,
    'confidence': 'medium',
    'high_demand_windows': const [],
    'reason': null,
  };

  EarningsForecastRowController controller(Map<String, dynamic> json) => EarningsForecastRowController(
    repository: EarningsForecastRepository(send: (_) async => http.Response(jsonEncode(json), 200)),
    locale: 'en_CA',
  );

  for (final dark in [false, true]) {
    final name = dark ? 'dark' : 'light';
    testWidgets('earnings forecast row, $name', (tester) async {
      useSurface(tester, size: const Size(390, 420));
      final cad = Get.put(controller(body('CAD', 420.2, 579.4)), tag: 'cad');
      final eur = Get.put(controller(body('EUR', 1190, 1310)), tag: 'eur');
      final hid = Get.put(controller(body('CAD', 420.2, 579.4)), tag: 'hid');

      await tester.pumpWidget(
        arsbTestApp(
          Builder(
            builder: (context) {
              final p = ArsbPalette.of(context);
              Widget card(Widget row) => Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                decoration: BoxDecoration(
                  color: p.sheet,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: p.outline),
                ),
                child: row,
              );
              return Container(
                key: const Key('golden'),
                width: 390,
                padding: const EdgeInsets.all(20),
                color: Theme.of(context).scaffoldBackgroundColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    card(EarningsForecastRow(controller: cad, amountsHidden: () => false)),
                    card(EarningsForecastRow(controller: eur, amountsHidden: () => false)),
                    card(EarningsForecastRow(controller: hid, amountsHidden: () => true)),
                  ],
                ),
              );
            },
          ),
          dark: dark,
          size: const Size(390, 420),
          disableAnimations: true,
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await expectLater(
        find.byKey(const Key('golden')),
        matchesGoldenFile('earnings_forecast_row_$name.png'),
      );
    });
  }
}
