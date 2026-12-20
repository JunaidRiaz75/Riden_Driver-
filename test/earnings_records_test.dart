// Phase K Item 7b (driver): per-ride earnings records, the weekly / monthly
// statement, adjustment notices + the 48 h dispute flow, and the completion
// push's driver_earning / tip. Every driver surface here is built from
// payloads that ALSO carry every passenger-money key (fare_scan.dart) and is
// scanned for passenger amounts and fare labels (Amendment 3).

import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/models/earnings_record.dart';
import 'package:riden_driver_app/screens/earnings/earnings_records_screen.dart';
import 'package:riden_driver_app/services/earnings_record_push.dart';
import 'package:riden_driver_app/services/earnings_records_repository.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/theme/app_colors.dart';

import 'support/arsb_test_app.dart';
import 'support/fare_scan.dart';

final _now = DateTime.utc(2026, 10, 10, 12);

Map<String, dynamic> _adj({
  String id = 'adj1',
  double amount = -3.2,
  String reason = 'fare_correction',
  String status = 'none',
  bool canDispute = true,
  DateTime? windowEnds,
  String? complaintId,
  String? complaintNumber,
}) => {
  'adjustment_id': id,
  'ride_id': 'ride1',
  'amount': amount,
  'currency': 'CAD',
  'reason_code': reason,
  // The server's own label says "Fare correction"; the app never shows it.
  'reason_label': 'Fare correction',
  'created_at': '2026-10-10T10:00:00Z',
  'notice_sent_at': '2026-10-10T10:00:00Z',
  'payout_id': null,
  'dispute': {
    'status': status,
    'window_ends_at': (windowEnds ?? _now.add(const Duration(hours: 46)))
        .toIso8601String(),
    'can_dispute': canDispute,
    'complaint_id': complaintId,
    'complaint_number': complaintNumber,
  },
  // Passenger money that must never be read.
  'fare': 77.7,
  'platform_commission': 5.5,
};

/// A record that still carries every passenger key (an older server or a
/// scrub regression).
Map<String, dynamic> _record({
  String rideId = 'ride1',
  List<Map<String, dynamic>>? adjustments,
  bool onHold = false,
}) => hostileRide({
  'ride_id': rideId,
  'kind': 'trip',
  'settled_at': '2026-10-09T18:00:00Z',
  'driver_earning': 18.4,
  'tip': 3.0,
  'adjustments_total': -3.2,
  'total_earned': 18.2,
  'payout_id': null,
  'on_hold': onHold,
  'payment_capture_failed': false,
  'adjustments': ?adjustments,
});

Map<String, dynamic> _statement() => hostileRide({
  'period': 'week',
  'period_start': '2026-10-05',
  'period_end': '2026-10-11',
  'tz': 'America/Vancouver',
  'currency': 'CAD',
  'trips': 2,
  'cancellation_compensations': 0,
  'driver_earning': 36.8,
  'tips': 3.0,
  'adjustments': -3.2,
  'total_earned': 36.6,
  'on_hold': 18.2,
  'records': [_record(), _record(rideId: 'ride2', onHold: true)],
});

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

EarningsRecordsRepository _repo({
  http.Response Function(Uri url)? get,
  http.Response Function(Uri url, Object? body)? post,
}) => EarningsRecordsRepository(
  apiBase: 'https://api.test',
  get: (url) async => (get ?? (_) => _json({}))(url),
  post: (url, {body}) async => (post ?? (_, _) => _json({}))(url, body),
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool dark = false,
}) async {
  useSurface(tester, size: const Size(390, 1400));
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        child,
        dark: dark,
        scaffold: false,
        size: const Size(390, 1400),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  arsbTestSetUp();

  group('parsing (net + tip only)', () {
    test('a record reads only the driver\'s keys', () {
      final r = EarningsRecord.fromJson(_record(adjustments: [_adj()]))!;
      expect(r.rideId, 'ride1');
      expect(r.driverEarning, 18.4);
      expect(r.tip, 3.0);
      expect(r.adjustmentsTotal, -3.2);
      expect(r.totalEarned, 18.2);
      expect(r.kindLabel, 'Trip');
      expect(r.adjustments.single.amount, -3.2);
      expect(r.money(r.totalEarned), r'C$18.20');
    });

    test('page and statement', () {
      final page = EarningsRecordPage.fromJson({
        'items': [
          _record(),
          'junk',
          {'kind': 'trip'},
        ],
        'total': 45,
        'page': 1,
        'limit': 20,
      });
      expect(page.items, hasLength(1));
      expect(page.hasMore, isTrue);

      final s = EarningsStatement.fromJson(_statement());
      expect(s.period, 'week');
      expect(s.trips, 2);
      expect(s.totalEarned, 36.6);
      expect(s.onHold, 18.2);
      expect(s.records, hasLength(2));
      expect(statementRangeLabel(s), '5 Oct – 11 Oct 2026');
    });

    test('adjustment wording never says "fare"', () {
      final a = EarningsAdjustment.fromJson(_adj())!;
      expect(a.description, r'We deducted C$3.20 — earnings correction');
      expect(passengerFareLabel.hasMatch(a.description), isFalse);
      final add = EarningsAdjustment.fromJson(
        _adj(amount: 4, reason: 'wait_time'),
      )!;
      expect(add.description, r'We added C$4.00 — waiting time');
      for (final code in [
        'fare_correction',
        'route_issue',
        'wait_time',
        'toll_correction',
        'safety_refund',
        'goodwill',
        'cleaning_fee',
        'damage',
        'duplicate_charge',
        'other',
        null,
      ]) {
        expect(
          passengerFareLabel.hasMatch(driverAdjustmentReason(code)),
          isFalse,
          reason: '$code',
        );
      }
    });

    test('dispute window', () {
      final open = EarningsAdjustment.fromJson(_adj())!;
      expect(open.canDisputeAt(_now), isTrue);
      expect(disputeCountdown(open.timeLeft(_now)!), '46 h 00 min left');
      expect(open.canDisputeAt(_now.add(const Duration(hours: 47))), isFalse);
      expect(
        EarningsAdjustment.fromJson(
          _adj(canDispute: false),
        )!.canDisputeAt(_now),
        isFalse,
      );
      expect(
        EarningsAdjustment.fromJson(_adj(status: 'open'))!.canDisputeAt(_now),
        isFalse,
      );
    });
  });

  group('repository', () {
    test('records: query and parse', () async {
      Uri? asked;
      final r = await _repo(
        get: (u) {
          asked = u;
          return _json({
            'items': [_record()],
            'total': 1,
            'page': 1,
            'limit': 20,
          });
        },
      ).records(start: DateTime(2026, 10, 1), end: DateTime(2026, 10, 10));
      expect(asked!.path, '/driver-earnings/records');
      expect(asked!.queryParameters['start_date'], '2026-10-01');
      expect(asked!.queryParameters['end_date'], '2026-10-10');
      expect(r.status, RecordsStatus.ok);
      expect(r.data!.items.single.totalEarned, 18.2);
    });

    test(
      'older server (404) is unsupported; 500 / offline is failed',
      () async {
        expect(
          (await _repo(
            get: (_) => _json({'detail': 'Not Found'}, 404),
          ).records()).status,
          RecordsStatus.unsupported,
        );
        expect(
          (await _repo(get: (_) => _json({}, 500)).statement('week')).status,
          RecordsStatus.failed,
        );
        final offline = EarningsRecordsRepository(
          apiBase: 'https://api.test',
          get: (_) async => throw Exception('offline'),
        );
        expect((await offline.record('r')).status, RecordsStatus.failed);
      },
    );

    test('statement query', () async {
      Uri? asked;
      await _repo(
        get: (u) {
          asked = u;
          return _json(_statement());
        },
      ).statement('month', date: DateTime(2026, 9, 3));
      expect(asked!.path, '/driver-earnings/statement');
      expect(asked!.queryParameters, {'period': 'month', 'date': '2026-09-03'});
    });

    test(
      'dispute: opened, window closed, already disputed, not party, failure',
      () async {
        Uri? url;
        Object? sent;
        final opened = await _repo(
          post: (u, b) {
            url = u;
            sent = b;
            return _json({
              'adjustment_id': 'adj1',
              'ride_id': 'ride1',
              'side': 'driver',
              'dispute_status': 'open',
              'complaint_id': 'c1',
              'complaint_number': 'C-0042',
              'opened_at': '2026-10-10T12:00:00Z',
              'payout_line_held': true,
            });
          },
        ).dispute('ride1', 'adj1', message: ' wrong ');
        expect(url!.path, '/rides/ride1/adjustments/adj1/dispute');
        expect(jsonDecode(sent as String), {'message': 'wrong'});
        expect(opened.outcome, DisputeOutcome.opened);
        expect(opened.complaintId, 'c1');

        Future<DisputeOutcome> outcome(int status, [String? code]) async =>
            (await _repo(
              post: (_, _) => _json({
                'detail': code == null
                    ? 'Adjustment not found'
                    : {'code': code, 'message': 'x'},
              }, status),
            ).dispute('r', 'a')).outcome;
        expect(
          await outcome(409, 'DISPUTE_WINDOW_CLOSED'),
          DisputeOutcome.windowClosed,
        );
        expect(
          await outcome(409, 'ALREADY_DISPUTED'),
          DisputeOutcome.alreadyDisputed,
        );
        expect(await outcome(404), DisputeOutcome.notFound);
        expect(await outcome(500), DisputeOutcome.failed);
      },
    );
  });

  group('pushes', () {
    late List<String> opened;
    late List<(String, String)> notices;
    late int refreshed;

    setUp(() {
      EarningsRecordPush.resetForTests();
      opened = [];
      notices = [];
      refreshed = 0;
      EarningsRecordPush.openRecord = opened.add;
      EarningsRecordPush.refreshEarnings = () => refreshed++;
      EarningsRecordPush.notice = (t, m) => notices.add((t, m));
    });
    tearDown(EarningsRecordPush.resetForTests);

    Map<String, dynamic> adjusted() => {
      'type': 'earnings_adjusted',
      'ride_id': 'ride1',
      'adjustment_id': 'adj1',
      'amount': '-3.20',
      'currency': 'CAD',
      'reason_code': 'fare_correction',
      'dispute_until': '2026-10-12T12:00:00Z',
    };

    RemoteMessage msg(Map<String, dynamic> data, {String? id, String? body}) =>
        RemoteMessage(
          messageId: id,
          data: data,
          notification: body == null
              ? null
              : RemoteNotification(title: 'x', body: body),
        );

    test(
      'adjustment, foreground: notice in the push\'s words, else plain fallback',
      () {
        expect(
          NotificationRouter.handle(
            msg(adjusted(), id: 'm1', body: 'We deducted CAD 3.20'),
          ),
          isTrue,
        );
        expect(notices.single, (
          'Your earnings were adjusted',
          'We deducted CAD 3.20',
        ));
        expect(NotificationRouter.handle(msg(adjusted(), id: 'm2')), isTrue);
        expect(
          notices.last.$2,
          startsWith(r'We deducted C$3.20 — earnings correction.'),
        );
        expect(refreshed, 2);
        expect(opened, isEmpty);
        // The same message delivered twice: one notice.
        NotificationRouter.handle(msg(adjusted(), id: 'm2'));
        expect(notices, hasLength(2));
      },
    );

    test('adjustment tap / bell row opens the ride\'s record', () {
      expect(NotificationRouter.handle(msg(adjusted()), opened: true), isTrue);
      expect(NotificationRouter.openFromData(adjusted()), isTrue);
      expect(opened, ['ride1', 'ride1']);
      expect(notices, isEmpty);
    });

    Map<String, dynamic> completed() => hostileRide({
      'ride_id': 'ride1',
      'status': 'completed',
      'driver_earning': '18.40',
      'tip': '3.00',
      'currency': 'CAD',
      'audience': 'driver',
    });

    test('completion push: driver_earning / tip only', () {
      expect(EarningsRecordPush.isCompletion(completed()), isTrue);
      final text = EarningsRecordPush.completionMessage(completed())!;
      expect(text, r'You earned C$18.40. Tip: C$3.00.');
      expectNoPassengerFare([text], where: 'completion push');
      expect(
        EarningsRecordPush.completionMessage({'ride_id': 'r', 'fare': 77.7}),
        isNull,
      );
    });

    test('completion push: refreshes, and a tap opens the record', () {
      NotificationRouter.handle(msg(completed()));
      expect(refreshed, 1);
      expect(opened, isEmpty);
      NotificationRouter.handle(msg(completed()), opened: true);
      expect(opened, ['ride1']);
      expect(NotificationRouter.openFromData(completed()), isTrue);
      expect(opened, ['ride1', 'ride1']);
    });

    test('other ride pushes are not completions', () {
      expect(
        EarningsRecordPush.isCompletion({'ride_id': 'r', 'status': 'accepted'}),
        isFalse,
      );
      expect(
        EarningsRecordPush.isCompletion({
          'ride_id': 'r',
          'status': 'completed',
        }),
        isFalse,
      );
      expect(
        EarningsRecordPush.isCompletion({
          'type': 'tip_received',
          'ride_id': 'r',
          'status': 'completed',
          'driver_earning': 1,
        }),
        isFalse,
      );
    });
  });

  group('screens never show the rider\'s fare', () {
    testWidgets('records list', (tester) async {
      await _pump(
        tester,
        EarningsRecordsScreen(
          clock: () => _now,
          repo: _repo(
            get: (_) => _json({
              'items': [_record(), _record(rideId: 'r2', onHold: true)],
              'total': 2,
              'page': 1,
              'limit': 50,
            }),
          ),
        ),
      );
      final texts = renderedTexts(tester);
      expect(texts.join('\n'), contains(r'C$18.20'));
      expect(texts.join('\n'), contains('on hold'));
      expectNoPassengerFare(texts, where: 'records list');
      expect(
        tester.widget<Text>(find.text(r'C$18.20').first).style?.color,
        RidenColors.money(false),
      );
    });

    testWidgets('weekly statement', (tester) async {
      await _pump(
        tester,
        EarningsRecordsScreen(
          clock: () => _now,
          repo: _repo(
            get: (u) {
              return u.path.endsWith('/statement')
                  ? _json(_statement())
                  : _json({'items': [], 'total': 0});
            },
          ),
        ),
      );
      await tester.tap(find.text('Week'));
      await tester.pump();
      await tester.pump();
      final texts = renderedTexts(tester);
      final all = texts.join('\n');
      expect(all, contains('Total earned'));
      expect(all, contains(r'C$36.60'));
      expect(all, contains(r'-C$3.20'));
      expect(all, contains('on hold while a dispute is open'));
      expectNoPassengerFare(texts, where: 'statement');
      expect(
        tester.widget<Text>(find.text(r'C$36.60')).style?.color,
        RidenColors.money(false),
      );
    });

    testWidgets('older server: a calm message, nothing else', (tester) async {
      await _pump(
        tester,
        EarningsRecordsScreen(
          repo: _repo(get: (_) => _json({'detail': 'Not Found'}, 404)),
        ),
      );
      expect(find.text('Trip records are not available yet.'), findsOneWidget);
    });

    testWidgets('entry hides on an older server and shows on a new one', (
      tester,
    ) async {
      await _pump(
        tester,
        EarningsRecordsEntry(repo: _repo(get: (_) => _json({}, 404))),
      );
      expect(find.text('Trip records & statements'), findsNothing);
      await _pump(
        tester,
        EarningsRecordsEntry(
          key: const ValueKey('new'),
          repo: _repo(get: (_) => _json({'items': [], 'total': 0})),
        ),
      );
      expect(find.text('Trip records & statements'), findsOneWidget);
    });

    testWidgets('one ride\'s record with an adjustment', (tester) async {
      await _pump(
        tester,
        EarningsRecordDetailScreen(
          rideId: 'ride1',
          clock: () => _now,
          repo: _repo(get: (_) => _json(_record(adjustments: [_adj()]))),
        ),
      );
      final texts = renderedTexts(tester);
      final all = texts.join('\n');
      expect(all, contains('Your earnings'));
      expect(all, contains(r'C$18.40'));
      expect(all, contains(r'We deducted C$3.20 — earnings correction'));
      expect(all, contains('46 h 00 min left'));
      expectNoPassengerFare(texts, where: 'record detail');
    });

    testWidgets('dark theme uses shared text and earnings colors', (
      tester,
    ) async {
      await _pump(
        tester,
        EarningsRecordDetailScreen(
          rideId: 'ride1',
          repo: _repo(get: (_) => _json(_record())),
        ),
        dark: true,
      );
      expect(
        tester.widget<Text>(find.text(r'C$18.20')).style?.color,
        RidenColors.money(true),
      );
      expect(
        tester.widget<Text>(find.text('Trip record')).style?.color,
        RidenColors.textPrimary,
      );
    });
  });

  group('dispute flow', () {
    Future<void> pumpSection(
      WidgetTester tester,
      Map<String, dynamic> adj,
      Future<DisputeResult> Function(EarningsAdjustment, String?) onDispute, {
      void Function(String)? onOpenTicket,
    }) async {
      await _pump(
        tester,
        Scaffold(
          body: EarningsAdjustmentsSection(
            adjustments: [EarningsAdjustment.fromJson(adj)!],
            clock: () => _now,
            onDispute: onDispute,
            onOpenTicket: onOpenTicket,
          ),
        ),
      );
    }

    testWidgets('window open: confirm → ticket opened → View ticket', (
      tester,
    ) async {
      String? message;
      String? ticket;
      await pumpSection(tester, _adj(), (a, m) async {
        message = m;
        return const DisputeResult(
          DisputeOutcome.opened,
          complaintId: 'c1',
          complaintNumber: 'C-0042',
        );
      }, onOpenTicket: (id) => ticket = id);
      await tester.tap(find.text('Dispute'));
      await tester.pumpAndSettle();
      expect(find.text('Dispute this adjustment?'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('dispute-message')),
        'I waited 10 min',
      );
      await tester.tap(find.text('Open dispute'));
      await tester.pumpAndSettle();
      expect(message, 'I waited 10 min');
      expect(find.text("We've opened a ticket"), findsOneWidget);
      await tester.tap(find.text('View ticket').last);
      await tester.pumpAndSettle();
      expect(ticket, 'c1');
      expect(find.text('Dispute'), findsNothing);
      expect(find.text('Dispute open · ticket C-0042'), findsOneWidget);
    });

    testWidgets('window closed: no button', (tester) async {
      await pumpSection(
        tester,
        _adj(windowEnds: _now.subtract(const Duration(minutes: 1))),
        (_, _) async => throw StateError('must not be called'),
      );
      expect(find.text('Dispute'), findsNothing);
      expect(find.text('Dispute window closed'), findsOneWidget);
    });

    testWidgets('already disputed (from the server): status shown', (
      tester,
    ) async {
      await pumpSection(
        tester,
        _adj(
          status: 'open',
          canDispute: false,
          complaintId: 'c9',
          complaintNumber: 'C-0009',
        ),
        (_, _) async => throw StateError('must not be called'),
      );
      expect(find.text('Dispute'), findsNothing);
      expect(find.text('Dispute open · ticket C-0009'), findsOneWidget);
    });

    testWidgets('409 window closed / already disputed after tapping', (
      tester,
    ) async {
      await pumpSection(
        tester,
        _adj(),
        (_, _) async => const DisputeResult(DisputeOutcome.windowClosed),
      );
      await tester.tap(find.text('Dispute'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open dispute'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('window for this adjustment has closed'),
        findsOneWidget,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Dispute'), findsNothing);

      await pumpSection(
        tester,
        _adj(id: 'adj2'),
        (_, _) async => const DisputeResult(DisputeOutcome.alreadyDisputed),
      );
      await tester.tap(find.text('Dispute'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open dispute'));
      await tester.pumpAndSettle();
      expect(find.textContaining('already been disputed'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Dispute open'), findsOneWidget);
    });
  });
}
