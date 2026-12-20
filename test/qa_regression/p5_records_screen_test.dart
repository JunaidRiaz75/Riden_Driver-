// P5 repros against EarningsRecordsScreen (lib/screens/earnings/earnings_records_screen.dart).
//  P5-01: Trips tab fetches page 1 (limit 50) only and never pages.
//  P5-02: Week "Previous"/"Next" uses Duration(days: 7) on a local DateTime,
//         which crosses a DST change by 168 h, landing in the wrong week.
//         Run with TZ=America/Winnipeg.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/screens/earnings/earnings_records_screen.dart';
import 'package:riden_driver_app/services/earnings_records_repository.dart';

import '../support/arsb_test_app.dart';

http.Response _json(Object body) => http.Response(jsonEncode(body), 200,
    headers: {'content-type': 'application/json'});

Map<String, dynamic> _rec(int i) => {
      'ride_id': 'ride$i',
      'kind': 'trip',
      'settled_at': '2026-10-0${1 + i % 9}T18:00:00Z',
      'driver_earning': 10.0,
      'tip': 0,
      'adjustments_total': 0,
      'total_earned': 10.0,
      'currency': 'CAD',
    };

Future<void> _pump(WidgetTester tester, Widget child) async {
  useSurface(tester, size: const Size(390, 1400));
  await tester.pumpWidget(ScreenUtilInit(
    designSize: const Size(390, 844),
    builder: (_, _) => arsbTestApp(child, scaffold: false, size: const Size(390, 1400)),
  ));
  await tester.pump();
  await tester.pump();
}

void main() {
  arsbTestSetUp();

  testWidgets('P5-01 trips list reaches records beyond the first page', (tester) async {
    final urls = <Uri>[];
    const total = 120;
    final repo = EarningsRecordsRepository(
      apiBase: 'https://api.test',
      get: (u) async {
        urls.add(u);
        final page = int.parse(u.queryParameters['page']!);
        final limit = int.parse(u.queryParameters['limit']!);
        final start = (page - 1) * limit;
        final items = [for (var i = start; i < total && i < start + limit; i++) _rec(i)];
        return _json({'items': items, 'total': total, 'page': page, 'limit': limit});
      },
      post: (u, {body}) async => _json({}),
    );
    await _pump(tester, EarningsRecordsScreen(clock: () => DateTime(2026, 10, 10), repo: repo));
    for (var i = 0; i < 20; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pump();
      await tester.pump();
    }
    final pages = urls.map((u) => u.queryParameters['page']).toSet();
    // Expected: the driver can reach all 120 records (page 2+ requested).
    expect(pages, contains('2'),
        reason: 'only pages requested: $pages; ${total - 50} records unreachable');
    expect(pages, containsAll(['1', '2', '3']), reason: 'all 120 records reachable');
    expect(pages, isNot(contains('4')), reason: 'no request past the last page');
  });

  testWidgets('P5-02 week Previous across spring-forward lands in the previous week',
      (tester) async {
    // Guard: the repro needs a DST zone (TZ=America/Winnipeg).
    expect(DateTime(2026, 3, 1).timeZoneOffset != DateTime(2026, 3, 9).timeZoneOffset, isTrue,
        reason: 'run with TZ=America/Winnipeg');
    final dates = <String?>[];
    final repo = EarningsRecordsRepository(
      apiBase: 'https://api.test',
      get: (u) async {
        if (u.path.endsWith('/statement')) {
          dates.add(u.queryParameters['date']);
          return _json({'period': 'week', 'currency': 'CAD', 'records': []});
        }
        return _json({'items': [], 'total': 0, 'page': 1, 'limit': 50});
      },
      post: (u, {body}) async => _json({}),
    );
    // Monday 9 Mar 2026, 00:30 local (week Mar 9–15; DST began Sun Mar 8).
    await _pump(tester, EarningsRecordsScreen(clock: () => DateTime(2026, 3, 9, 0, 30), repo: repo));
    await tester.tap(find.text('Week'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byTooltip('Previous'));
    await tester.pump();
    await tester.pump();
    // Expected: a day in Mon Mar 2 – Sun Mar 8. Actual: 2026-03-01 (the week before).
    final d = DateTime.parse(dates.last!);
    expect(!d.isBefore(DateTime(2026, 3, 2)) && d.isBefore(DateTime(2026, 3, 9)), isTrue,
        reason: 'Previous week requested date=${dates.last}');
  });
}
