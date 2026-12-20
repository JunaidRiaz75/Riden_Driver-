// P5 repros: payout detail rides drill-down + payout history filters.
// Harness copied from test/widgets/payout_sheets_test.dart.
// Payout detail + history sheets against a scripted /driver-payouts server:
// the chart comes from `chart` (hidden when absent), a held payout's action
// button reports its type, the < > arrows load the neighbouring payout, and
// the history filters go out as the endpoint's query params.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/Home_options/payout_detail_sheet.dart';
import 'package:riden_driver_app/Home_options/payout_history_sheet.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

import '../support/device_harness.dart' show installFakeSecureStorage, resetDeviceState;

Widget _app(Widget child) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, _) => GetMaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(body: child),
      ),
    );

Map<String, dynamic> _detail(String id,
        {Map<String, dynamic>? chart,
        Map<String, dynamic>? action,
        String? holdTitle,
        String? prev,
        String? next,
        double amount = 231.5}) =>
    {
      'payout_id': id,
      'status': action == null ? 'paid' : 'on_hold',
      'status_badge': action == null ? 'Paid' : 'On Hold',
      'accent': action == null ? 'green' : 'amber',
      'amount': amount,
      'gross_amount': amount,
      'tips_amount': 0,
      'deductions': 0,
      'currency': 'CAD',
      'period_label': 'Sep 22–28 earnings',
      'period_start': '2026-09-22',
      'period_end': '2026-09-28',
      'scheduled_for': '2026-10-05',
      'note': null,
      'hold_reason': action == null ? null : 'bank_details_missing',
      'hold_title': holdTitle,
      'action': action,
      'chart': chart,
      'stats': {
        'total_earning': amount,
        'currency': 'CAD',
        'total_rides': 10,
        'complete_rides': 9,
        'cancelled_rides': 1,
        'period_total_rides': 3,
        'period_complete_rides': 3,
        'period_cancelled_rides': 0,
      },
      'previous_payout_id': prev,
      'next_payout_id': next,
    };

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  late List<http.Request> requests;
  late Map<String, Map<String, dynamic>> details;
  late Map<String, dynamic> list;
  late List<Map<String, dynamic>> rides;
  var failList = false;

  http.Client client() => MockClient((req) async {
        requests.add(req);
        final p = req.url.path;
        Object body;
        if (p.endsWith('/rides')) {
          // Real contract: page/limit default 1/20 (driver_payout_routes.py:79).
          final page = int.tryParse(req.url.queryParameters['page'] ?? '') ?? 1;
          final limit = int.tryParse(req.url.queryParameters['limit'] ?? '') ?? 20;
          final s = (page - 1) * limit;
          body = {'items': rides.skip(s).take(limit).toList(), 'total': rides.length, 'page': page, 'limit': limit};
        } else if (p == '/driver-payouts') {
          if (failList) return http.Response('{"detail":"boom"}', 500, request: req);
          body = list;
        } else {
          final d = details[p.split('/').last];
          if (d == null) return http.Response('{"detail":"Not found"}', 404);
          body = d;
        }
        return http.Response(jsonEncode(body), 200,
            headers: {'content-type': 'application/json'}, request: req);
      });

  setUp(() async {
    resetDeviceState({'is_logged_in': true, 'auth_token': 'access-1'});
    Get.reset();
    requests = [];
    details = {};
    list = {'items': [], 'total': 0, 'page': 1, 'limit': 20};
    rides = [];
    failList = false;
  });

  Future<void> bootAuth(WidgetTester tester) async {
    await tester.runAsync(() async {
      final auth = Get.put(AuthController());
      await auth.ready;
    });
  }

  Future<void> pumpSheet(WidgetTester tester, Widget sheet) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(_app(sheet));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }, client);
  }


  PayoutDetailSheet detailSheet() => PayoutDetailSheet(
        onHomePressed: () {},
        onMenuPressed: () {},
        onBackPressed: () {},
        onActionPressed: () {},
        currentActionText: '',
        payoutId: 'p2',
        amount: '\$0.00',
        period: '',
        statusColor: Colors.blue,
      );

  Map<String, dynamic> ride(int i, {String at = '2026-09-23T18:00:00Z'}) => {
        'ride_id': 'r$i',
        'completed_at': at,
        'pickup_address': 'A$i',
        'dropoff_address': 'B$i',
        'driver_earning': 10.0,
        'tip': 0,
        'total_earned': 10.0,
        'currency': 'CAD',
      };

  testWidgets('P5-03 "Rides in this payout" lists every ride of the payout',
      (tester) async {
    await bootAuth(tester);
    details['p2'] = _detail('p2');
    rides = [for (var i = 0; i < 45; i++) ride(i)];
    await pumpSheet(tester, detailSheet());
    // Expected 45 rows; actual 20 (first page only, no page/limit sent).
    expect(find.text('total earned', skipOffstage: false), findsNWidgets(45));
  });

  testWidgets('P5-04 ride row date is the driver-local day, not the UTC day',
      (tester) async {
    expect(DateTime.parse('2026-09-24T03:00:00Z').toLocal().day, 23,
        reason: 'run with TZ=America/Winnipeg');
    await bootAuth(tester);
    details['p2'] = _detail('p2');
    // 22:00 Sep 23 in Winnipeg.
    rides = [ride(1, at: '2026-09-24T03:00:00Z')];
    await pumpSheet(tester, detailSheet());
    expect(find.text(r'2026-09-23 · earned C$10.00', skipOffstage: false), findsOneWidget);
  });

  testWidgets('P5-05 a failed filter fetch does not keep the old list under the new filter',
      (tester) async {
    await bootAuth(tester);
    list = {
      'items': [
        {
          'payout_id': 'p9', 'status': 'scheduled', 'status_badge': 'Scheduled',
          'accent': 'blue', 'amount': 50.0, 'currency': 'CAD',
          'title': 'Arrives Apr 14', 'subtitle': 'Apr 1–7 earnings',
        }
      ],
      'total': 1, 'page': 1, 'limit': 20,
    };
    await pumpSheet(
      tester,
      PayoutHistorySheet(
        onHomePressed: () {}, onMenuPressed: () {}, onBackPressed: () {},
        onActionPressed: () {}, currentActionText: '',
        onPayoutPressed: (_, _, _, _) {},
      ),
    );
    expect(find.text(r'C$50.00'), findsOneWidget);
    failList = true;
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Processing'));
      await tester.pump();
      await tester.tap(find.text('Processing'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }, client);
    expect(requests.last.url.queryParameters['status'], 'processing');
    // Expected: the Scheduled payout is not presented under the "Paid" chip.
    expect(find.text(r'C$50.00'), findsNothing,
        reason: 'the Scheduled payout is still listed under the Processing chip');
    expect(find.text("Couldn't load your payouts."), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });
}
