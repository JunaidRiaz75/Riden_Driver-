import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/models/earnings_forecast.dart';
import 'package:riden_driver_app/models/earnings_forecast_view_model.dart';
import 'package:riden_driver_app/services/earnings_forecast_repository.dart';

/// intl uses a narrow no-break space before "PM" and a no-break space in many
/// currency formats; compare with plain spaces.
String _plain(String? s) => (s ?? '').replaceAll(RegExp(r'\s'), ' ');

Map<String, dynamic> _body({
  String currency = 'CAD',
  num earned = 100,
  Object? band = const {'low': 190.0, 'high': 210.0},
  String confidence = 'high',
  int days = 40,
  int weeks = 8,
  List<Map<String, dynamic>> windows = const [],
  String? reason,
}) => {
  'currency': currency,
  'week_start': '2026-09-28T00:00:00-05:00',
  'earned_so_far': earned,
  'estimated_week': band,
  'based_on_days': days,
  'history_weeks': weeks,
  'confidence': confidence,
  'high_demand_windows': windows,
  'reason': reason,
};

const _ruleWindow = {
  'day_of_week': 4,
  'start_hour': 17,
  'end_hour': 20,
  'multiplier': 1.5,
  'source': 'rule',
};
const _historyWindow = {
  'day_of_week': 1,
  'start_hour': 18,
  'end_hour': 19,
  'multiplier': 1.62,
  'source': 'history',
};

Future<EarningsForecastViewModel> _vm(
  Map<String, dynamic> body, {
  String locale = 'en_US',
  bool? use24Hour,
}) async => EarningsForecastViewModel(
  EarningsForecast.fromJson(body),
  locale: await EarningsForecastViewModel.prepareLocale(locale),
  use24Hour: use24Hour,
);

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  group('EarningsForecast.fromJson', () {
    test('parses the full contract', () {
      final f = EarningsForecast.fromJson(
        _body(windows: [_ruleWindow, _historyWindow]),
      );
      expect(f.currency, 'CAD');
      expect(f.earnedSoFar, 100.0);
      expect(f.estimatedWeek!.low, 190.0);
      expect(f.estimatedWeek!.high, 210.0);
      expect(f.hasEstimate, isTrue);
      expect(f.basedOnDays, 40);
      expect(f.historyWeeks, 8);
      expect(f.confidence, ForecastConfidence.high);
      expect(f.reason, isNull);
      expect(f.weekStart, DateTime(2026, 9, 28));
      expect(f.windows, hasLength(2));
      expect(f.windows[0].source, ForecastWindowSource.rule);
      expect(f.windows[0].dayOfWeek, 4);
      expect(f.windows[0].multiplier, 1.5);
      expect(f.windows[1].source, ForecastWindowSource.history);
    });

    test('reads the week as the market-local calendar date, whatever the offset', () {
      final f = EarningsForecast.fromJson({
        ..._body(),
        'week_start': '2026-09-28T00:00:00-07:00',
      });
      expect(f.weekStart, DateTime(2026, 9, 28));
    });

    test('insufficient history: null band, reason kept', () {
      final f = EarningsForecast.fromJson(
        _body(band: null, confidence: 'low', reason: 'insufficient_history'),
      );
      expect(f.estimatedWeek, isNull);
      expect(f.hasEstimate, isFalse);
      expect(f.reason, 'insufficient_history');
      expect(f.confidence, ForecastConfidence.low);
    });

    test('integers and strings are tolerated; bad windows are dropped, not fatal', () {
      final f = EarningsForecast.fromJson(
        _body(
          earned: 100,
          band: {'low': 190, 'high': '210.5'},
          windows: [
            _ruleWindow,
            {..._ruleWindow, 'day_of_week': 7},
            {..._ruleWindow, 'end_hour': 17},
            {..._ruleWindow, 'end_hour': 25},
            {..._ruleWindow, 'start_hour': -1},
            {..._ruleWindow, 'source': 'mystery'},
            {'nonsense': true},
          ],
        ),
      );
      expect(f.earnedSoFar, 100.0);
      expect(f.estimatedWeek!.high, 210.5);
      expect(f.windows, hasLength(1));
    });

    test('an inverted band is pulled together, not shown backwards', () {
      final f = EarningsForecast.fromJson(
        _body(band: {'low': 200.0, 'high': 150.0}),
      );
      expect(f.estimatedWeek!.low, 200.0);
      expect(f.estimatedWeek!.high, 200.0);
    });

    test('unknown confidence reads as low', () {
      expect(
        EarningsForecast.fromJson(_body(confidence: 'certain')).confidence,
        ForecastConfidence.low,
      );
    });

    test('rejects a body with no currency or no earned amount', () {
      expect(
        () => EarningsForecast.fromJson(_body(currency: '')),
        throwsFormatException,
      );
      expect(
        () => EarningsForecast.fromJson({..._body()}..remove('earned_so_far')),
        throwsFormatException,
      );
      expect(() => EarningsForecast.fromJson([1, 2]), throwsFormatException);
      expect(() => EarningsForecast.fromJson(null), throwsFormatException);
    });
  });

  group('view model: money', () {
    test('CAD range, whole units rounded outward', () async {
      final vm = await _vm(
        _body(band: {'low': 190.4, 'high': 209.1}),
        locale: 'en_CA',
      );
      expect(vm.rangeText(), r'$190–$210');
      expect(vm.cardLabel(), r'This week: est. $190–$210');
    });

    test('earned so far keeps the cents', () async {
      final vm = await _vm(_body(earned: 142.5), locale: 'en_CA');
      expect(vm.earnedText(), r'$142.50');
    });

    test('a range that collapses to one amount shows that amount once', () async {
      final vm = await _vm(
        _body(band: {'low': 120.0, 'high': 120.0}),
        locale: 'en_CA',
      );
      expect(vm.rangeText(), r'$120');
    });

    test('takes the symbol from the response currency, not a hard-coded one', () async {
      final eur = await _vm(_body(currency: 'EUR'), locale: 'en_US');
      expect(eur.rangeText(), '€190–€210');
      expect(eur.rangeText(), isNot(contains(r'$')));

      final gbp = await _vm(_body(currency: 'GBP'), locale: 'en_GB');
      expect(gbp.rangeText(), '£190–£210');

      // Not CAD/USD and not a symbol-currency either: Pakistan.
      final pkr = await _vm(_body(currency: 'PKR'), locale: 'en_US');
      expect(pkr.rangeText(), 'Rs190–Rs210');
      expect(pkr.cardLabel(), 'This week: est. Rs190–Rs210');
      expect(pkr.earnedText(), 'Rs100.00');

      // A code intl has no symbol for falls back to the code itself.
      final odd = await _vm(_body(currency: 'XYZ'), locale: 'en_US');
      expect(odd.rangeText(), 'XYZ190–XYZ210');
    });

    test('currency code is case-insensitive', () async {
      final vm = await _vm(_body(currency: 'eur'), locale: 'en_US');
      expect(vm.rangeText(), '€190–€210');
    });

    test('a zero-decimal currency has no cents anywhere', () async {
      final vm = await _vm(
        _body(currency: 'JPY', earned: 12345, band: {'low': 20000.0, 'high': 24000.0}),
        locale: 'ja_JP',
      );
      expect(vm.earnedText(), '¥12,345');
      expect(vm.rangeText(), '¥20,000–¥24,000');
    });

    test('the device locale drives separators and symbol placement', () async {
      final vm = await _vm(
        _body(currency: 'EUR', earned: 1234.5, band: {'low': 1500.0, 'high': 1800.0}),
        locale: 'de_DE',
      );
      expect(_plain(vm.earnedText()), '1.234,50 €');
      expect(_plain(vm.rangeText()), '1.500 €–1.800 €');
    });

    test('hidden amounts are masked everywhere, not partially', () async {
      final vm = await _vm(_body(), locale: 'en_CA');
      expect(vm.cardLabel(hidden: true), 'This week: est. ••••');
      expect(vm.earnedText(hidden: true), '••••');
      expect(vm.rangeText(hidden: true), '••••');
      expect(vm.cardLabel(hidden: true), isNot(contains(r'$')));
    });
  });

  group('view model: states and copy', () {
    test('no estimate says so quietly and keeps showing earned so far', () async {
      final vm = await _vm(
        _body(band: null, confidence: 'low', reason: 'insufficient_history', days: 5, weeks: 1),
        locale: 'en_CA',
      );
      expect(vm.hasEstimate, isFalse);
      expect(vm.rangeText(), isNull);
      expect(vm.cardLabel(), 'Not enough history yet');
      expect(vm.cardLabel(hidden: true), 'Not enough history yet');
      expect(vm.earnedText(), r'$100.00');
      expect(vm.basedOnText, contains('more of your driving history'));
    });

    test('based-on text pluralises', () async {
      expect(
        (await _vm(_body(days: 40, weeks: 8))).basedOnText,
        'Based on 40 days of driving over 8 weeks',
      );
      expect(
        (await _vm(_body(days: 1, weeks: 1))).basedOnText,
        'Based on 1 day of driving over 1 week',
      );
    });

    test('confidence labels', () async {
      expect((await _vm(_body(confidence: 'high'))).confidenceLabel, 'High confidence');
      expect((await _vm(_body(confidence: 'medium'))).confidenceLabel, 'Medium confidence');
      expect((await _vm(_body(confidence: 'low'))).confidenceLabel, 'Low confidence');
    });

    test('week label comes from the market-local Monday', () async {
      expect((await _vm(_body())).weekLabel, 'Week of Sep 28');
      expect((await _vm({..._body()}..['week_start'] = null)).weekLabel, isNull);
    });
  });

  group('view model: windows', () {
    test('weekday numbering is 0 = Monday ... 6 = Sunday', () async {
      final vm = await _vm(_body());
      expect(
        [for (var d = 0; d < 7; d++) vm.dayName(d)],
        ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'],
      );
    });

    test('weekday names follow the device locale', () async {
      final fr = await _vm(_body(), locale: 'fr_CA');
      expect(fr.dayName(4), 'vendredi');
      expect(fr.dayName(0), 'lundi');
      final de = await _vm(_body(), locale: 'de_DE');
      expect(de.dayName(4), 'Freitag');
      final ja = await _vm(_body(), locale: 'ja_JP');
      expect(ja.dayName(6), '日曜日');
    });

    test('12 or 24 hour follows the device', () async {
      final h12 = await _vm(_body(), locale: 'en_US', use24Hour: false);
      expect(_plain(h12.hourLabel(17)), '5 PM');
      expect(_plain(h12.hourLabel(0)), '12 AM');
      expect(_plain(h12.hourLabel(24)), '12 AM'); // midnight ending the day
      expect(_plain(h12.hourLabel(9)), '9 AM');

      final h24 = await _vm(_body(), locale: 'en_US', use24Hour: true);
      expect(h24.hourLabel(17), '17:00');
      expect(h24.hourLabel(24), '00:00');
      expect(h24.hourLabel(9), '09:00');
    });

    test('with no explicit preference the locale decides', () async {
      expect(_plain((await _vm(_body(), locale: 'en_US')).hourLabel(17)), '5 PM');
      expect((await _vm(_body(), locale: 'de_DE')).hourLabel(17), '17 Uhr');
    });

    test('window lines: rule and history read differently', () async {
      final vm = await _vm(
        _body(windows: [_ruleWindow, _historyWindow]),
        locale: 'en_US',
        use24Hour: false,
      );
      final lines = vm.windowLines;
      expect(lines, hasLength(2));

      expect(lines[0].day, 'Friday');
      expect(_plain(lines[0].time), '5 PM – 8 PM');
      expect(lines[0].detail, 'Thrust ×1.5');

      expect(lines[1].day, 'Tuesday');
      expect(_plain(lines[1].time), '6 PM – 7 PM');
      expect(lines[1].detail, 'Your best hours · ×1.62 your usual');
    });

    test('a window to midnight reads as 00; time style and decimals follow the locale', () async {
      final vm = await _vm(
        _body(windows: [
          {'day_of_week': 5, 'start_hour': 22, 'end_hour': 24, 'multiplier': 1.3, 'source': 'rule'},
        ]),
        locale: 'fr_CA',
        use24Hour: true,
      );
      expect(vm.windowLines.single.day, 'samedi');
      // French writes 24 h times as "22 h 00".
      expect(_plain(vm.windowLines.single.time), '22 h 00 – 00 h 00');
      expect(vm.windowLines.single.detail, 'Thrust ×1,3');
    });

    test('no windows: an empty list, not an error', () async {
      expect((await _vm(_body())).windowLines, isEmpty);
    });
  });

  group('locale preparation', () {
    test('an unknown locale falls back instead of throwing', () async {
      expect(await EarningsForecastViewModel.prepareLocale('xx_YY'), 'en_US');
      final vm = EarningsForecastViewModel(
        EarningsForecast.fromJson(_body()),
        locale: 'qq_ZZ',
      );
      expect(vm.locale, 'en_US');
    });

    test('a regional locale intl only has as a language keeps the language', () async {
      expect(await EarningsForecastViewModel.prepareLocale('de_DE'), 'de');
    });
  });

  group('repository', () {
    EarningsForecastRepository repoWith(
      Future<http.Response> Function(Uri url) reply, {
      List<Uri>? log,
      DateTime Function()? clock,
    }) => EarningsForecastRepository(
      send: (url) {
        log?.add(url);
        return reply(url);
      },
      clock: clock,
    );

    test('calls GET /drivers/me/earnings-forecast', () async {
      final calls = <Uri>[];
      final repo = repoWith((_) async => _json(_body()), log: calls);
      final f = await repo.fetch();
      expect(f, isNotNull);
      expect(f!.currency, 'CAD');
      expect(calls.single.path, '/drivers/me/earnings-forecast');
      expect(calls.single.toString(), isNot(contains('/auth/')));
    });

    test('404 (flag off) hides the card: null, and is remembered', () async {
      final calls = <Uri>[];
      final repo = repoWith((_) async => _json({'detail': 'Not Found'}, 404), log: calls);
      expect(await repo.fetch(), isNull);
      expect(await repo.fetch(), isNull);
      expect(calls, hasLength(1));
    });

    test('server error, forbidden, unauthorised: null, never thrown', () async {
      for (final status in [401, 403, 500, 503]) {
        final repo = repoWith((_) async => _json({'detail': 'x'}, status));
        expect(await repo.fetch(), isNull, reason: '$status');
      }
    });

    test('network failure and timeout: null, never thrown', () async {
      expect(
        await repoWith((_) async => throw const FormatException('boom')).fetch(),
        isNull,
      );
      expect(
        await repoWith((_) => Future.error(TimeoutException('slow'))).fetch(),
        isNull,
      );
    });

    test('an unreadable or incomplete 200 body: null', () async {
      expect(await repoWith((_) async => http.Response('<html>', 200)).fetch(), isNull);
      expect(await repoWith((_) async => _json({'currency': 'CAD'})).fetch(), isNull);
      expect(await repoWith((_) async => _json([])).fetch(), isNull);
    });

    test('failures are not remembered: the next mount tries again', () async {
      var n = 0;
      final repo = repoWith((_) async {
        n++;
        return n == 1 ? _json({'detail': 'x'}, 500) : _json(_body());
      });
      expect(await repo.fetch(), isNull);
      expect((await repo.fetch())!.currency, 'CAD');
      expect(n, 2);
    });

    test('a good answer is reused inside the ttl and refreshed after it', () async {
      var now = DateTime(2026, 9, 30, 12);
      var n = 0;
      final repo = repoWith(
        (_) async => _json(_body(earned: 100.0 + n++)),
        clock: () => now,
      );
      expect((await repo.fetch())!.earnedSoFar, 100.0);
      now = now.add(const Duration(minutes: 4));
      expect((await repo.fetch())!.earnedSoFar, 100.0);
      expect(n, 1);
      now = now.add(const Duration(minutes: 2));
      expect((await repo.fetch())!.earnedSoFar, 101.0);
      expect((await repo.fetch(force: true))!.earnedSoFar, 102.0);
    });

    test('concurrent callers share one request', () async {
      var n = 0;
      final gate = Completer<http.Response>();
      final repo = repoWith((_) {
        n++;
        return gate.future;
      });
      final a = repo.fetch();
      final b = repo.fetch();
      gate.complete(_json(_body()));
      expect(await a, isNotNull);
      expect(await b, isNotNull);
      expect(n, 1);
    });

    test('reset forgets the remembered answer', () async {
      var n = 0;
      final repo = repoWith((_) async {
        n++;
        return _json(_body());
      });
      await repo.fetch();
      repo.reset();
      await repo.fetch();
      expect(n, 2);
    });
  });
}
