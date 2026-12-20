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

import '../support/device_harness.dart'
    show installFakeSecureStorage, resetDeviceState;
import '../support/fare_scan.dart';

Widget _app(Widget child) => ScreenUtilInit(
  designSize: const Size(390, 844),
  builder: (context, _) => GetMaterialApp(
    theme: ThemeData.dark(),
    home: Scaffold(body: child),
  ),
);

Map<String, dynamic> _detail(
  String id, {
  Map<String, dynamic>? chart,
  Map<String, dynamic>? action,
  String? holdTitle,
  String? prev,
  String? next,
  double amount = 231.5,
}) => {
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

  http.Client client() => MockClient((req) async {
    requests.add(req);
    final p = req.url.path;
    Object body;
    if (p.endsWith('/rides')) {
      body = {'items': rides, 'total': rides.length, 'page': 1, 'limit': 20};
    } else if (p == '/driver-payouts') {
      body = list;
    } else {
      final d = details[p.split('/').last];
      if (d == null) return http.Response('{"detail":"Not found"}', 404);
      body = d;
    }
    return http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json'},
      request: req,
    );
  });

  setUp(() async {
    resetDeviceState({'is_logged_in': true, 'auth_token': 'access-1'});
    Get.reset();
    requests = [];
    details = {};
    list = {'items': [], 'total': 0, 'page': 1, 'limit': 20};
    rides = [];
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

  PayoutDetailSheet detailSheet({void Function(String)? onAction}) =>
      PayoutDetailSheet(
        onHomePressed: () {},
        onMenuPressed: () {},
        onBackPressed: () {},
        onActionPressed: () {},
        currentActionText: '',
        payoutId: 'p2',
        amount: '\$0.00',
        period: '',
        statusColor: Colors.blue,
        onPayoutAction: onAction,
      );

  testWidgets('chart bars come from `chart`; amount uses the currency', (
    tester,
  ) async {
    await bootAuth(tester);
    details['p2'] = _detail(
      'p2',
      chart: {
        'bars': [
          {
            'day': '2026-09-22',
            'label': '22',
            'amount': 120.0,
            'ride_count': 2,
          },
          {
            'day': '2026-09-23',
            'label': '23',
            'amount': 231.5,
            'ride_count': 3,
          },
        ],
        'max_amount': 231.5,
        'currency': 'CAD',
      },
    );
    await pumpSheet(tester, detailSheet());
    expect(find.text(r'C$231.50'), findsWidgets);
    expect(find.text('22'), findsOneWidget);
    expect(find.text('23'), findsOneWidget);
    expect(find.text(r'C$250'), findsOneWidget); // axis top
    // The old mock's fixed labels are gone.
    expect(find.text('27'), findsNothing);
  });

  testWidgets(
    'statement ride rows: earned, tip and total earned; never the fare or a %',
    (tester) async {
      await bootAuth(tester);
      details['p2'] = _detail('p2');
      rides = [
        {
          'ride_id': 'r1',
          'completed_at': '2026-09-23T18:00:00Z',
          'pickup_address': '1 Main St, Vancouver',
          'dropoff_address': '2 Side St, Vancouver',
          'driver_earning': 14.25,
          'tip': 2.0,
          'total_earned': 16.25,
          'currency': 'CAD',
          // An older server's passenger keys: never shown.
          'final_fare': 88.8,
          'driver_share_percent': 72.5,
        },
        {
          'ride_id': 'r2',
          'completed_at': '2026-09-24T18:00:00Z',
          'pickup_address': '3 Oak St',
          'dropoff_address': '4 Elm St',
          'driver_earning': 9.0,
          'tip': 0,
          'currency': 'CAD',
        },
      ];
      await pumpSheet(tester, detailSheet());
      expect(find.text('Rides in this payout'), findsOneWidget);
      expect(
        find.text(r'2026-09-23 · earned C$14.25 · tip C$2.00'),
        findsOneWidget,
      );
      expect(find.text(r'C$16.25'), findsOneWidget);
      expect(find.text(r'2026-09-24 · earned C$9.00'), findsOneWidget);
      expect(find.text(r'C$9.00'), findsOneWidget);
      expect(find.text('total earned'), findsNWidgets(2));
      expectNoPassengerFare(renderedTexts(tester), where: 'payout statement');
    },
  );

  testWidgets('a payout with GST/HST says so under the amount', (tester) async {
    await bootAuth(tester);
    details['p2'] = {..._detail('p2', amount: 105), 'gst_amount': 5.0};
    await pumpSheet(tester, detailSheet());
    expect(find.text(r'Includes C$5.00 GST/HST · you remit it'), findsOneWidget);
  });

  testWidgets('no GST/HST on the payout: no note', (tester) async {
    await bootAuth(tester);
    details['p2'] = _detail('p2');
    await pumpSheet(tester, detailSheet());
    expect(find.byKey(const ValueKey('payout-gst-note')), findsNothing);
  });

  testWidgets('no chart in the response → no chart drawn', (tester) async {
    await bootAuth(tester);
    details['p2'] = _detail('p2');
    await pumpSheet(tester, detailSheet());
    expect(find.text(r'C$250'), findsNothing);
    expect(find.text('22'), findsNothing);
  });

  testWidgets(
    'a held payout shows its hold title and the action reports its type',
    (tester) async {
      await bootAuth(tester);
      final tapped = <String>[];
      details['p2'] = _detail(
        'p2',
        holdTitle: 'Bank Details Required',
        action: {
          'label': 'Add Bank',
          'type': 'open_bank_details',
          'target': 'driver/payout-method',
        },
      );
      await pumpSheet(tester, detailSheet(onAction: tapped.add));
      expect(find.text('Bank Details Required'), findsOneWidget);
      await tester.tap(find.byKey(const Key('payout_fix_issue')));
      expect(tapped, ['open_bank_details']);
    },
  );

  testWidgets('the < arrow loads previous_payout_id', (tester) async {
    await bootAuth(tester);
    details['p2'] = _detail('p2', prev: 'p1');
    details['p1'] = _detail('p1', amount: 99, next: 'p2');
    await pumpSheet(tester, detailSheet());
    expect(find.text(r'C$231.50'), findsWidgets);
    await http.runWithClient(() async {
      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }, client);
    expect(requests.any((r) => r.url.path == '/driver-payouts/p1'), isTrue);
    expect(find.text(r'C$99.00'), findsWidgets);
  });

  testWidgets('history: sort and status filters go out as query params', (
    tester,
  ) async {
    await bootAuth(tester);
    list = {
      'items': [
        {
          'payout_id': 'p9',
          'status': 'on_hold',
          'status_badge': 'On Hold',
          'accent': 'amber',
          'amount': 50.0,
          'currency': 'CAD',
          'title': 'Verification Required Apr 7',
          'subtitle': 'Apr 1–7 earnings',
          'period_start': '2026-04-01',
          'period_end': '2026-04-07',
          'scheduled_for': '2026-04-14',
          'action': {
            'label': 'Fix Issue',
            'type': 'open_verification',
            'target': 'x',
          },
        },
      ],
      'total': 1,
      'page': 1,
      'limit': 20,
    };
    final tapped = <String>[];
    await pumpSheet(
      tester,
      PayoutHistorySheet(
        onHomePressed: () {},
        onMenuPressed: () {},
        onBackPressed: () {},
        onActionPressed: () {},
        currentActionText: '',
        onPayoutPressed: (_, _, _, _) {},
        onPayoutAction: tapped.add,
      ),
    );
    expect(requests.last.url.queryParameters, {
      'sort': 'latest_to_old',
      'page': '1',
      'limit': '20',
    });
    expect(find.text(r'C$50.00'), findsOneWidget);

    await tester.tap(find.text('Fix Issue'));
    expect(tapped, ['open_verification']);

    await http.runWithClient(() async {
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.tap(find.byKey(const Key('payout_sort')));
      await settle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Highest Amount'),
      );
      await settle();
      await tester.tap(find.text('Scheduled'));
      await settle();
    }, client);
    expect(requests.last.url.queryParameters, {
      'sort': 'highest_amount',
      'status': 'scheduled',
      'page': '1',
      'limit': '20',
    });
  });

  testWidgets('scheduled payouts sheet opens with scheduled status selected', (
    tester,
  ) async {
    await bootAuth(tester);
    list = {
      'items': [
        {
          'payout_id': 'p10',
          'status': 'scheduled',
          'status_badge': 'Scheduled',
          'accent': 'blue',
          'amount': 50.0,
          'currency': 'CAD',
          'title': 'Arrives Apr 14',
          'subtitle': 'Apr 1–7 earnings',
        },
        {
          'payout_id': 'p11',
          'status': 'paid',
          'status_badge': 'Paid',
          'accent': 'green',
          'amount': 75.0,
          'currency': 'CAD',
          'title': 'Paid Apr 7',
          'subtitle': 'Mar 31–Apr 6 earnings',
        },
      ],
      'total': 1,
      'page': 1,
      'limit': 20,
    };

    await pumpSheet(
      tester,
      PayoutHistorySheet(
        title: 'Scheduled Payouts',
        initialStatus: 'scheduled',
        lockStatusFilter: true,
        onHomePressed: () {},
        onMenuPressed: () {},
        onBackPressed: () {},
        onActionPressed: () {},
        currentActionText: '',
        onPayoutPressed: (_, _, _, _) {},
      ),
    );

    expect(requests.last.url.queryParameters, {
      'sort': 'latest_to_old',
      'status': 'scheduled',
      'page': '1',
      'limit': '20',
    });
    expect(find.text('Scheduled Payouts'), findsOneWidget);
    expect(find.text(r'C$50.00'), findsOneWidget);
    expect(find.text(r'C$75.00'), findsNothing);
    expect(find.text('Paid'), findsNothing);
    expect(
      find.byKey(const Key('payout-status-filters')),
      findsNothing,
      reason: 'the locked scheduled screen hides status-switching chips',
    );
  });
}
