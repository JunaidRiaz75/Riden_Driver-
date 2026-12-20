import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/earning_controller.dart';
import 'package:riden_driver_app/services/earnings_forecast_repository.dart';
import 'package:riden_driver_app/widgets/earnings_forecast_card.dart';

/// The real controller needs the whole auth stack to boot; this one is the
/// same privacy toggle without it.
class _FakeEarningController extends EarningController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

String _plain(String s) => s.replaceAll(RegExp(r'\s'), ' ');

Map<String, dynamic> _body({
  String currency = 'CAD',
  Object? band = const {'low': 190.0, 'high': 210.0},
  List<Map<String, dynamic>> windows = const [],
  String? reason,
}) => {
  'currency': currency,
  'week_start': '2026-09-28T00:00:00-05:00',
  'earned_so_far': 142.5,
  'estimated_week': band,
  'based_on_days': 40,
  'history_weeks': 8,
  'confidence': 'medium',
  'high_demand_windows': windows,
  'reason': reason,
};

const _windows = [
  {
    'day_of_week': 4,
    'start_hour': 17,
    'end_hour': 20,
    'multiplier': 1.5,
    'source': 'rule',
  },
  {
    'day_of_week': 1,
    'start_hour': 18,
    'end_hour': 19,
    'multiplier': 1.6,
    'source': 'history',
  },
];

EarningsForecastRepository _repo(Future<http.Response> Function() reply) =>
    EarningsForecastRepository(send: (_) => reply());

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  tearDown(Get.reset);

  Future<void> pump(
    WidgetTester tester,
    EarningsForecastRepository repo, {
    bool Function()? hidden = _visible,
    String locale = 'en_CA',
    bool? use24Hour,
  }) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => GetMaterialApp(
          theme: ThemeData.dark(),
          // What the OS reports through MediaQuery for the 24-hour setting.
          builder: use24Hour == null
              ? null
              : (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(alwaysUse24HourFormat: use24Hour),
                  child: child!,
                ),
          home: Scaffold(
            body: Stack(
              children: [
                Positioned(
                  bottom: 96,
                  left: 15,
                  right: 15,
                  child: EarningsForecastCard(
                    repository: repo,
                    amountsHidden: hidden,
                    locale: locale,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // fetch -> prepareLocale -> setState
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  final cardFinder = find.byKey(const ValueKey('earnings-forecast-card'));

  void expectNothingShown(WidgetTester tester) {
    expect(cardFinder, findsNothing);
    expect(find.textContaining('This week'), findsNothing);
    expect(find.textContaining('Not enough history'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('rror'), findsNothing);
  }

  group('hidden when there is nothing to show', () {
    testWidgets('endpoint 404 (flag off): no card at all', (tester) async {
      await pump(tester, _repo(() async => _json({'detail': 'Not Found'}, 404)));
      expectNothingShown(tester);
    });

    for (final status in [401, 403, 500, 503]) {
      testWidgets('HTTP $status: no card, no banner', (tester) async {
        await pump(tester, _repo(() async => _json({'detail': 'x'}, status)));
        expectNothingShown(tester);
      });
    }

    testWidgets('network error: no card, no banner', (tester) async {
      await pump(tester, _repo(() => Future.error(TimeoutException('slow'))));
      expectNothingShown(tester);
    });

    testWidgets('garbage body: no card', (tester) async {
      await pump(tester, _repo(() async => http.Response('nope', 200)));
      expectNothingShown(tester);
    });

    testWidgets('while loading it shows nothing, not a spinner', (tester) async {
      final gate = Completer<http.Response>();
      await pump(tester, _repo(() => gate.future));
      expectNothingShown(tester);
      gate.complete(_json(_body()));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(cardFinder, findsOneWidget);
    });
  });

  group('the card', () {
    testWidgets('shows This week: est. low–high in the response currency', (tester) async {
      await pump(tester, _repo(() async => _json(_body())));
      expect(find.text(r'This week: est. $190–$210'), findsOneWidget);
      expect(find.text('Medium confidence · tap for details'), findsOneWidget);
    });

    testWidgets('another currency: its own symbol, no hard-coded dollar sign', (tester) async {
      await pump(
        tester,
        _repo(() async => _json(_body(currency: 'PKR'))),
        locale: 'en_US',
      );
      expect(find.text('This week: est. Rs190–Rs210'), findsOneWidget);
      expect(find.textContaining(r'$'), findsNothing);
    });

    testWidgets('too little history: a quiet "Not enough history yet"', (tester) async {
      await pump(
        tester,
        _repo(() async => _json(_body(band: null, reason: 'insufficient_history'))),
      );
      expect(find.text('Not enough history yet'), findsOneWidget);
      expect(find.textContaining('est.'), findsNothing);
      expect(cardFinder, findsOneWidget);
    });

    testWidgets('amounts follow the hide-earnings privacy toggle', (tester) async {
      await pump(tester, _repo(() async => _json(_body())), hidden: () => true);
      expect(find.text('This week: est. ••••'), findsOneWidget);
      expect(find.textContaining('190'), findsNothing);
    });

    testWidgets('the shared EarningController toggle reveals and hides it live', (tester) async {
      final ec = Get.put<EarningController>(_FakeEarningController());
      expect(ec.earningsHidden.value, isTrue); // hidden by default
      await pump(tester, _repo(() async => _json(_body())), hidden: null);
      expect(find.text('This week: est. ••••'), findsOneWidget);

      ec.toggleEarningsVisibility();
      await tester.pump();
      expect(find.text(r'This week: est. $190–$210'), findsOneWidget);

      ec.toggleEarningsVisibility();
      await tester.pump();
      expect(find.text('This week: est. ••••'), findsOneWidget);
    });
  });

  group('the detail sheet', () {
    testWidgets('earned so far, range, confidence and peak windows', (tester) async {
      await pump(tester, _repo(() async => _json(_body(windows: _windows))));

      await tester.tap(cardFinder);
      await tester.pumpAndSettle();

      expect(find.text('This week'), findsOneWidget);
      expect(find.text('Week of Sep 28'), findsOneWidget);
      expect(find.text('Earned so far'), findsOneWidget);
      expect(find.text(r'$142.50'), findsOneWidget);
      expect(find.text('Estimated week'), findsOneWidget);
      expect(find.text(r'$190–$210'), findsOneWidget);
      expect(find.text('Confidence'), findsOneWidget);
      expect(find.text('Medium'), findsOneWidget);
      expect(find.text('Based on 40 days of driving over 8 weeks'), findsOneWidget);

      expect(find.text('Peak windows'), findsOneWidget);
      expect(find.text('Friday'), findsOneWidget);
      expect(find.text('Tuesday'), findsOneWidget);
      // en_CA writes 12-hour times as "5 p.m."
      expect(
        find.byWidgetPredicate(
          (w) => w is Text && _plain(w.data ?? '') == '5 p.m. – 8 p.m.',
        ),
        findsOneWidget,
      );
      expect(find.text('Thrust ×1.5'), findsOneWidget);
      expect(find.text('Your best hours · ×1.6 your usual'), findsOneWidget);
    });

    testWidgets('24-hour device: 24-hour times', (tester) async {
      await pump(
        tester,
        _repo(() async => _json(_body(windows: _windows))),
        use24Hour: true,
      );

      await tester.tap(cardFinder);
      await tester.pumpAndSettle();

      expect(find.text('17:00 – 20:00'), findsOneWidget);
      expect(find.text('18:00 – 19:00'), findsOneWidget);
    });

    testWidgets('12-hour device: 12-hour times even where the locale is 24-hour', (tester) async {
      await pump(
        tester,
        _repo(() async => _json(_body(windows: _windows))),
        locale: 'fr_CA',
        use24Hour: false,
      );

      await tester.tap(cardFinder);
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is Text && _plain(w.data ?? '') == '5 p.m. – 8 p.m.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('weekday names are localised', (tester) async {
      await pump(
        tester,
        _repo(() async => _json(_body(windows: _windows))),
        locale: 'fr_CA',
      );
      await tester.tap(cardFinder);
      await tester.pumpAndSettle();
      expect(find.text('vendredi'), findsOneWidget);
      expect(find.text('mardi'), findsOneWidget);
      expect(find.text('Friday'), findsNothing);
    });

    testWidgets('no estimate: earned so far still shown, quiet range, no windows', (tester) async {
      await pump(
        tester,
        _repo(() async => _json(_body(band: null, reason: 'insufficient_history'))),
      );
      await tester.tap(cardFinder);
      await tester.pumpAndSettle();

      expect(find.text(r'$142.50'), findsOneWidget);
      expect(find.text('Not enough history yet'), findsWidgets);
      expect(find.text('Confidence'), findsNothing);
      expect(find.text('No peak windows to show yet.'), findsOneWidget);
    });

    testWidgets('hidden amounts are masked in the sheet too', (tester) async {
      await pump(
        tester,
        _repo(() async => _json(_body(windows: _windows))),
        hidden: () => true,
      );
      await tester.tap(cardFinder);
      await tester.pumpAndSettle();

      expect(find.textContaining('142'), findsNothing);
      expect(find.textContaining('190'), findsNothing);
      expect(find.text('••••'), findsNWidgets(2));
    });
  });
}

bool _visible() => false;
