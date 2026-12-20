// In-trip issue reports (DESIGN §4.4): the client flag (missing = hidden),
// the categories call with its fallback, the report call and every answer it
// can get, the 24 h window, the report sheet with its SOS prompt, the entry
// hiding itself, and the pushes for a reviewed report.

import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Menu/Activities/report_issue_screen.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/trip_issue.dart';
import 'package:riden_driver_app/screens/trip_issues/my_reports_sheet.dart';
import 'package:riden_driver_app/screens/trip_issues/trip_issue_entry.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/services/trip_issue_push.dart';
import 'package:riden_driver_app/services/trip_issue_repository.dart';

import 'support/arsb_test_app.dart';

http.Response _json(Object? body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _view({bool sos = false, String status = 'open'}) => {
  'id': 'ti-1',
  'issue_number': 'TI-000123',
  'ride_id': 'ride-1',
  'category': 'unsafe_passenger',
  'category_label': 'Unsafe passenger',
  'severity': 'high',
  'urgent': false,
  'status': status,
  'created_at': '2026-10-09T10:00:00',
  'resolved_at': null,
  'show_sos_prompt': sos,
};

/// A repository answering from [routes] ("METHOD path" -> response) and
/// recording every call.
class _Fake {
  final List<http.Request> calls = [];
  final Map<String, http.Response Function(http.Request)> routes = {};

  TripIssueRepository repo() => TripIssueRepository(
    get: (url) async => _answer(http.Request('GET', url)),
    post: (url, {body}) async {
      final r = http.Request('POST', url);
      if (body is String) r.body = body;
      return _answer(r);
    },
  );

  http.Response _answer(http.Request r) {
    calls.add(r);
    final f = routes['${r.method} ${r.url.path}'];
    return f == null ? _json({'detail': 'Not Found'}, 404) : f(r);
  }
}

BookingModel _ride(String status, {String? completedAt}) =>
    BookingModel.fromJson({
      'id': 'ride-1',
      'status': status,
      'completed_at': ?completedAt,
    });

class _ReportsHost extends StatefulWidget {
  const _ReportsHost({required this.repository});

  final TripIssueRepository repository;

  @override
  State<_ReportsHost> createState() => _ReportsHostState();
}

class _ReportsHostState extends State<_ReportsHost> {
  var _screen = 'Support screen';

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_screen),
          ElevatedButton(
            onPressed: () => MyReportsSheet.show(
              context,
              repository: widget.repository,
              onDismiss: () => setState(() => _screen = 'Home screen'),
            ),
            child: const Text('Open reports'),
          ),
        ],
      ),
    ),
  );
}

void main() {
  arsbTestSetUp();

  late List<String> sheetNotices;
  setUp(() {
    TripIssueFlag.I.resetForTests();
    TripIssuePush.resetForTests();
    sheetNotices = [];
    ReportIssueSheet.notice = (t, m) => sheetNotices.add(t);
  });

  group('client flag', () {
    test('only a literal true turns reports on', () {
      expect(TripIssueFlag.enabledFrom({'trip_issues_enabled': true}), isTrue);
      expect(
        TripIssueFlag.enabledFrom({'trip_issues_enabled': 'true'}),
        isFalse,
      );
      expect(
        TripIssueFlag.enabledFrom({'behavioral_analytics_enabled': true}),
        isFalse,
        reason: 'an older server has no key: hidden',
      );
      expect(TripIssueFlag.enabledFrom(null), isFalse);
    });

    test('a failed flags call reads as off and is not cached', () async {
      var calls = 0;
      TripIssueFlag.fetcher = () async {
        calls++;
        if (calls == 1) throw StateError('503');
        return {'trip_issues_enabled': true};
      };
      expect(await TripIssueFlag.I.enabled(), isFalse);
      expect(await TripIssueFlag.I.enabled(), isTrue);
      expect(await TripIssueFlag.I.enabled(), isTrue);
      expect(calls, 2, reason: 'the good answer is cached');
    });

    test(
      'a 404 from the report endpoint hides reports for the session',
      () async {
        TripIssueFlag.fetcher = () async => {'trip_issues_enabled': true};
        expect(await TripIssueFlag.I.enabled(), isTrue);
        final fake = _Fake();
        final r = await fake.repo().submit('ride-1', category: 'other');
        expect(r.status, TripIssueSubmitStatus.unavailable);
        expect(await TripIssueFlag.I.enabled(), isFalse);
        expect(TripIssueFlag.I.cached, isFalse);
      },
    );
  });

  group('categories', () {
    test('from the API (list or {items})', () async {
      final fake = _Fake();
      fake.routes['GET /trip-issues/categories'] = (r) {
        expect(r.url.queryParameters['role'], 'driver');
        return _json([
          {
            'value': 'unsafe_passenger',
            'label': 'Unsafe rider',
            'severity': 'high',
          },
          {'value': 'other', 'label': 'Other', 'severity': 'normal'},
        ]);
      };
      final list = await fake.repo().categories();
      expect(list.map((c) => c.label), ['Unsafe rider', 'Other']);
      expect(list.first.high, isTrue);
      expect(
        TripIssueCategory.listFrom({
          'items': [
            {'value': 'x'},
          ],
        })!.single.label,
        'x',
      );
    });

    test('the bundled list when the call fails or is empty', () async {
      final fake = _Fake();
      expect(await fake.repo().categories(), TripIssueCategory.driverFallback);
      fake.routes['GET /trip-issues/categories'] = (_) => _json(<Object>[]);
      expect(await fake.repo().categories(), TripIssueCategory.driverFallback);
      final high = TripIssueCategory.driverFallback.where((c) => c.high);
      expect(high.map((c) => c.value), ['unsafe_passenger', 'harassment']);
    });
  });

  group('submit', () {
    test('posts the category, trimmed note, urgent and position', () async {
      final fake = _Fake();
      fake.routes['POST /driver-rides/ride-1/issues'] = (_) =>
          _json(_view(sos: true), 201);
      final r = await fake.repo().submit(
        'ride-1',
        category: 'unsafe_passenger',
        description: '  rider shouting  ',
        urgent: true,
        latitude: 49.28,
        longitude: -123.12,
      );
      expect(r.sent, isTrue);
      expect(r.issue!.issueNumber, 'TI-000123');
      expect(r.issue!.showSosPrompt, isTrue);
      expect(jsonDecode(fake.calls.single.body), {
        'category': 'unsafe_passenger',
        'description': 'rider shouting',
        'urgent': true,
        'latitude': 49.28,
        'longitude': -123.12,
      });
    });

    test(
      'no note, no position: neither key is sent; long notes are capped',
      () async {
        final fake = _Fake();
        fake.routes['POST /driver-rides/ride-1/issues'] = (_) => _json(_view());
        await fake.repo().submit('ride-1', category: 'other');
        expect(jsonDecode(fake.calls.last.body), {
          'category': 'other',
          'urgent': false,
        });
        await fake.repo().submit(
          'ride-1',
          category: 'other',
          description: 'x' * 1500,
        );
        expect(
          (jsonDecode(fake.calls.last.body)['description'] as String).length,
          1000,
        );
      },
    );

    test('every answer maps to its outcome', () async {
      final cases = <http.Response, TripIssueSubmitStatus>{
        _json({
          'detail': {'code': 'TRIP_ISSUE_WINDOW_CLOSED', 'message': 'closed'},
        }, 409): TripIssueSubmitStatus.windowClosed,
        _json({'detail': 'Too many'}, 429): TripIssueSubmitStatus.tooMany,
        _json({'detail': 'Method Not Allowed'}, 405):
            TripIssueSubmitStatus.unavailable,
        _json({
          'detail': {'code': 'X', 'message': 'Bad category'},
        }, 422): TripIssueSubmitStatus.rejected,
        _json({'detail': 'boom'}, 500): TripIssueSubmitStatus.failed,
      };
      for (final c in cases.entries) {
        TripIssueFlag.I.resetForTests();
        final fake = _Fake();
        fake.routes['POST /driver-rides/ride-1/issues'] = (_) => c.key;
        final r = await fake.repo().submit('ride-1', category: 'other');
        expect(r.status, c.value, reason: '${c.key.statusCode}');
      }
      final thrown = TripIssueRepository(
        get: (_) async => throw Exception(),
        post: (url, {body}) async => throw Exception(),
      );
      expect(
        (await thrown.submit('r', category: 'other')).status,
        TripIssueSubmitStatus.failed,
      );
      expect(await thrown.mine(), isNull);
    });

    test('my reports: {items} parsed; 404 hides reports', () async {
      final fake = _Fake();
      fake.routes['GET /trip-issues/mine'] = (r) {
        expect(r.url.queryParameters['limit'], '20');
        return _json({
          'items': [
            _view(status: 'resolved')
              ..['resolution_message'] = 'We spoke to the rider.',
          ],
        });
      };
      final items = await fake.repo().mine();
      expect(items!.single.statusLabel, 'Resolved');
      expect(items.single.resolutionMessage, 'We spoke to the rider.');
      expect(items.single.createdAt!.isUtc, isTrue, reason: 'zone-less = UTC');
      expect(await _Fake().repo().mine(), isNull);
      expect(TripIssueFlag.I.cached, isFalse);
    });
  });

  group('24 h window', () {
    final now = DateTime.utc(2026, 10, 9, 12);
    test('live rides are reportable from driver_assigned', () {
      for (final s in ['driver_assigned', 'driver_arrived', 'started']) {
        expect(TripIssueWindow.isOpen(_ride(s), now: now), isTrue, reason: s);
        expect(TripIssueWindow.isLive(_ride(s)), isTrue);
      }
      expect(TripIssueWindow.isOpen(_ride('requested'), now: now), isFalse);
      expect(TripIssueWindow.isOpen(_ride('expired'), now: now), isFalse);
      // Cancelled rides: see test/qa_regression/p6_trip_issue_cancelled_window_test.dart.
    });

    test('a finished trip for 24 h after it ended', () {
      expect(
        TripIssueWindow.isOpen(
          _ride('completed', completedAt: '2026-10-08T13:00:00Z'),
          now: now,
        ),
        isTrue,
      );
      expect(
        TripIssueWindow.isOpen(
          _ride('completed', completedAt: '2026-10-08T11:00:00Z'),
          now: now,
        ),
        isFalse,
      );
      expect(
        TripIssueWindow.isOpen(_ride('ended_early'), now: now),
        isTrue,
        reason: 'no end time: offered, the server decides',
      );
    });
  });

  group('report sheet', () {
    Future<void> tapVisible(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
    }

    Future<_Fake> pumpSheet(
      WidgetTester tester, {
      required Map<String, dynamic> answer,
      int status = 201,
      bool live = true,
      VoidCallback? onSos,
    }) async {
      useSurface(tester);
      final fake = _Fake();
      fake.routes['POST /driver-rides/ride-1/issues'] = (_) =>
          _json(answer, status);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => ReportIssueSheet(
                    rideId: 'ride-1',
                    rideLive: live,
                    repository: fake.repo(),
                    position: () => (lat: 49.28, lng: -123.12),
                    onSos: onSos,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
            dark: true,
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return fake;
    }

    testWidgets('fallback categories when the API has none; pick one first', (
      tester,
    ) async {
      await pumpSheet(tester, answer: _view());
      expect(find.text('Unsafe passenger'), findsOneWidget);
      expect(find.text('Something else'), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('trip-issue-submit')));
      await tester.pump();
      expect(find.text('Pick what happened.'), findsOneWidget);
    });

    testWidgets('dragging the issue sheet down closes it', (tester) async {
      await pumpSheet(tester, answer: _view());
      expect(find.byType(ReportIssueSheet), findsOneWidget);

      await tester.drag(
        find.byKey(const Key('trip-issue-drag-handle')),
        const Offset(0, 600),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ReportIssueSheet), findsNothing);
    });

    testWidgets(
      'a high-severity report on a live ride shows the SOS prompt; SOS opens the SOS flow',
      (tester) async {
        var sos = 0;
        final fake = await pumpSheet(
          tester,
          answer: _view(sos: true),
          onSos: () => sos++,
        );
        await tapVisible(
          tester,
          find.byKey(const Key('trip-issue-cat-unsafe_passenger')),
        );
        await tester.enterText(
          find.byKey(const Key('trip-issue-note')),
          'shouting',
        );
        await tapVisible(tester, find.byKey(const Key('trip-issue-urgent')));
        await tester.pump();
        await tapVisible(tester, find.byKey(const Key('trip-issue-submit')));
        await tester.pumpAndSettle();
        final body = jsonDecode(fake.calls.last.body);
        expect(body['urgent'], isTrue);
        expect(body['latitude'], 49.28, reason: 'live ride: position attached');
        expect(find.byType(ReportIssueSheet), findsNothing);
        expect(find.text("If you're in danger, use SOS"), findsOneWidget);
        await tester.tap(find.byKey(const Key('trip-issue-sos')));
        await tester.pumpAndSettle();
        expect(sos, 1);
        expect(find.text("If you're in danger, use SOS"), findsNothing);
      },
    );

    testWidgets('a normal report: no SOS prompt, no position after the trip', (
      tester,
    ) async {
      final fake = await pumpSheet(tester, answer: _view(), live: false);
      await tapVisible(
        tester,
        find.byKey(const Key('trip-issue-cat-route_problem')),
      );
      await tapVisible(tester, find.byKey(const Key('trip-issue-submit')));
      await tester.pumpAndSettle();
      expect(jsonDecode(fake.calls.last.body).containsKey('latitude'), isFalse);
      expect(find.text("If you're in danger, use SOS"), findsNothing);
      expect(find.byType(ReportIssueSheet), findsNothing);
      expect(sheetNotices, ['Report sent']);
    });

    testWidgets('window closed: the sheet stays open and says why', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        answer: {
          'detail': {'code': 'TRIP_ISSUE_WINDOW_CLOSED'},
        },
        status: 409,
      );
      await tapVisible(tester, find.byKey(const Key('trip-issue-cat-other')));
      await tapVisible(tester, find.byKey(const Key('trip-issue-submit')));
      await tester.pumpAndSettle();
      expect(find.byType(ReportIssueSheet), findsOneWidget);
      expect(find.textContaining('too old to report'), findsOneWidget);
    });
  });

  group('entry', () {
    Future<void> pumpEntry(
      WidgetTester tester,
      BookingModel b, {
      TripIssueRepository? repository,
      Future<void> Function()? onReported,
    }) async {
      useSurface(tester);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            TripIssueEntry(
              booking: b,
              repository: repository,
              onReported: onReported,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('hidden when the server has no flag (older server)', (
      tester,
    ) async {
      TripIssueFlag.fetcher = () async => {
        'behavioral_analytics_enabled': false,
      };
      await pumpEntry(tester, _ride('started'));
      expect(find.byKey(const Key('trip-issue-entry')), findsNothing);
    });

    testWidgets(
      'shown on a live ride with the flag on; hidden on a requested one',
      (tester) async {
        TripIssueFlag.fetcher = () async => {'trip_issues_enabled': true};
        await pumpEntry(tester, _ride('started'));
        expect(find.text('Report an issue'), findsOneWidget);
        await pumpEntry(tester, _ride('requested'));
        expect(find.byKey(const Key('trip-issue-entry')), findsNothing);
      },
    );

    testWidgets('calls onReported only after a report is sent', (tester) async {
      TripIssueFlag.fetcher = () async => {'trip_issues_enabled': true};
      final fake = _Fake();
      fake.routes['POST /driver-rides/ride-1/issues'] = (_) => _json(_view());
      var reported = 0;
      await pumpEntry(
        tester,
        _ride('started'),
        repository: fake.repo(),
        onReported: () async => reported++,
      );

      await tester.tap(find.byKey(const Key('trip-issue-entry')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('trip-issue-cat-other')));
      await tester.tap(find.byKey(const Key('trip-issue-cat-other')));
      await tester.ensureVisible(find.byKey(const Key('trip-issue-submit')));
      await tester.tap(find.byKey(const Key('trip-issue-submit')));
      await tester.pumpAndSettle();

      expect(reported, 1);
      expect(fake.calls.where((call) => call.method == 'POST'), hasLength(1));
    });

    testWidgets('My reports lists statuses', (tester) async {
      useSurface(tester);
      final fake = _Fake();
      fake.routes['GET /trip-issues/mine'] = (_) => _json({
        'items': [
          _view(status: 'acknowledged'),
          _view(status: 'resolved')..['id'] = 'ti-2',
        ],
      });
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) =>
              arsbTestApp(MyReportsSheet(repository: fake.repo())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('In review'), findsOneWidget);
      expect(find.text('Resolved'), findsOneWidget);
      TripIssuePush.changes.value++;
      await tester.pumpAndSettle();
      expect(fake.calls.length, 2, reason: 'a report update re-reads the list');
    });

    testWidgets('back arrow returns to the underlying support sheet', (
      tester,
    ) async {
      useSurface(tester);
      final fake = _Fake();
      fake.routes['GET /trip-issues/mine'] = (_) => _json({'items': []});
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(_ReportsHost(repository: fake.repo())),
        ),
      );
      await tester.tap(find.text('Open reports'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('my-reports-back')));
      await tester.pumpAndSettle();

      expect(find.text('Support screen'), findsOneWidget);
      expect(find.text('Home screen'), findsNothing);
      expect(find.text('My reports'), findsNothing);
    });

    testWidgets('drag handle closes reports and returns to home', (
      tester,
    ) async {
      useSurface(tester);
      final fake = _Fake();
      fake.routes['GET /trip-issues/mine'] = (_) => _json({'items': []});
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(_ReportsHost(repository: fake.repo())),
        ),
      );
      await tester.tap(find.text('Open reports'));
      await tester.pumpAndSettle();

      await tester.drag(
        find.byKey(const Key('my-reports-drag-handle')),
        const Offset(0, 100),
      );
      await tester.pumpAndSettle();

      expect(find.text('Home screen'), findsOneWidget);
      expect(find.text('My reports'), findsNothing);
    });
  });

  group('pushes', () {
    late List<String> notices;
    setUp(() {
      notices = [];
      TripIssuePush.notice = (t, m) => notices.add('$t|$m');
    });

    test(
      'trip_issue_resolved: one notice with the message, even if heard twice',
      () {
        final data = {
          'type': 'trip_issue_resolved',
          'issue_id': 'ti-1',
          'ride_id': 'ride-1',
          'message': 'We spoke to the rider.',
        };
        expect(NotificationRouter.handle(RemoteMessage(data: data)), isTrue);
        expect(TripIssuePush.handle({...data}, opened: false), isTrue);
        expect(notices, ['Your report was reviewed|We spoke to the rider.']);
      },
    );

    test('trip_issue_updated (not resolved) refreshes quietly', () {
      final before = TripIssuePush.changes.value;
      expect(
        TripIssuePush.handle({
          'type': 'trip_issue_updated',
          'id': 'ti-1',
          'status': 'acknowledged',
        }, opened: false),
        isTrue,
      );
      expect(notices, isEmpty);
      expect(TripIssuePush.changes.value, before + 1);
    });

    test('a tap opens My reports', () {
      var opened = 0;
      TripIssuePush.openMyReports = () => opened++;
      NotificationRouter.handle(
        RemoteMessage(
          data: const {'type': 'trip_issue_resolved', 'issue_id': 'ti-1'},
        ),
        opened: true,
      );
      expect(opened, 1);
      expect(notices, isEmpty);
    });

    test('anything else is not ours', () {
      expect(
        TripIssuePush.handle({'type': 'ride_message'}, opened: false),
        isFalse,
      );
    });
  });
}
