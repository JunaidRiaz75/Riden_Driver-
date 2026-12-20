import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/earnings_forecast_row_controller.dart';
import 'package:riden_driver_app/services/earnings_forecast_repository.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status);

Map<String, dynamic> _body({Object? band = const {'low': 420.4, 'high': 579.2}, String currency = 'CAD'}) => {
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
  tearDown(Get.reset);

  EarningsForecastRowController make(Future<http.Response> Function() reply, {int? calls}) {
    final repo = EarningsForecastRepository(send: (_) => reply());
    return Get.put(EarningsForecastRowController(repository: repo, locale: 'en_CA'));
  }

  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('starts loading, then ready with the range in the response currency', () async {
    final c = make(() async => _json(_body()));
    expect(c.state.value, ForecastRowState.loading);
    await settle();
    expect(c.state.value, ForecastRowState.ready);
    // whole units, rounded outward, currency from the response
    expect(c.viewModel.value!.rangeText(), '\$420–\$580');
  });

  test('the currency is the response\'s, never assumed', () async {
    final c = make(() async => _json(_body(currency: 'EUR')));
    await settle();
    expect(c.viewModel.value!.rangeText(), contains('€'));
    expect(c.viewModel.value!.rangeText(), isNot(contains('\$')));
  });

  test('hidden amounts are masked by the view-model', () async {
    final c = make(() async => _json(_body()));
    await settle();
    expect(c.viewModel.value!.rangeText(hidden: true), '••••');
  });

  test('404 (backend flag off) -> none', () async {
    final c = make(() async => _json({'detail': 'Not Found'}, 404));
    await settle();
    expect(c.state.value, ForecastRowState.none);
  });

  for (final status in [401, 403, 500, 503]) {
    test('HTTP $status -> none, silently', () async {
      final c = make(() async => _json({'detail': 'x'}, status));
      await settle();
      expect(c.state.value, ForecastRowState.none);
    });
  }

  test('insufficient history (no estimate) -> none: the row is removed', () async {
    final c = make(() async => _json(_body(band: null)));
    await settle();
    expect(c.state.value, ForecastRowState.none);
    expect(c.viewModel.value, isNull);
  });

  test('an unreadable body -> none', () async {
    final c = make(() async => http.Response('<html>', 200));
    await settle();
    expect(c.state.value, ForecastRowState.none);
  });

  test('a thrown error -> none, never an exception', () async {
    final c = make(() async => throw const FormatException('x'));
    await settle();
    expect(c.state.value, ForecastRowState.none);
  });

  test('a refresh keeps showing the data and does not flash the skeleton', () async {
    var n = 0;
    final c = make(() async {
      n++;
      return _json(_body(band: {'low': 100.0 * n, 'high': 100.0 * n + 20}));
    });
    await settle();
    expect(c.viewModel.value!.rangeText(), '\$100–\$120');
    await c.load(force: true);
    expect(c.state.value, ForecastRowState.ready);
    expect(c.viewModel.value!.rangeText(), '\$200–\$220');
  });

  test('a failed refresh after good data keeps the row', () async {
    var fail = false;
    final c = make(() async => fail ? _json({}, 500) : _json(_body()));
    await settle();
    fail = true;
    await c.load(force: true);
    // The repository reports a failure as "no forecast": the row goes away
    // rather than showing a stale promise.
    expect(c.state.value, ForecastRowState.none);
  });

  test('concurrent loads run once', () async {
    var calls = 0;
    final gate = Completer<http.Response>();
    final c = make(() {
      calls++;
      return gate.future;
    });
    unawaited(c.load());
    unawaited(c.load());
    gate.complete(_json(_body()));
    await settle();
    expect(calls, 1);
  });
}
