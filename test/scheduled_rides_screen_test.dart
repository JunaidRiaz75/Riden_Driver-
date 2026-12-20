// Scheduled rides screen (scheduled_contract.md, "Driver app"): day chips,
// rows, Reserve / Release confirms with the late-release warning, the paused
// banner and strikes, empty states, a push re-reading the lists, and the
// flag-gated Menu / Home Options entry.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/scheduled_reservations_flag.dart';
import 'package:riden_driver_app/models/scheduled_row.dart';
import 'package:riden_driver_app/screens/scheduled_rides/scheduled_ride_widgets.dart';
import 'package:riden_driver_app/screens/scheduled_rides/scheduled_rides_entry.dart';
import 'package:riden_driver_app/screens/scheduled_rides/scheduled_rides_screen.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/scheduled_ride_push.dart';
import 'package:riden_driver_app/services/scheduled_rides_repository.dart';

import 'support/arsb_test_app.dart';
import 'support/device_harness.dart';
import 'support/scheduled_fakes.dart';

void main() {
  installFakeSecureStorage();
  arsbTestSetUp();
  Get.testMode = true;

  late List<String> notices;

  setUp(() {
    resetDeviceState();
    Get.reset();
    ScheduledReservationsFlag.I.resetForTests();
    ClientConfigService.I.resetForTests();
    ScheduledRidePush.resetForTests();
    ScheduledRidesScreen.resetForTests();
    ScheduledRidesScreen.clock = () => scheduledNow;
    notices = [];
    ScheduledRidesScreen.notice = (ok, t, m) =>
        notices.add('${ok ? 'ok' : 'err'}|$t|$m');
  });
  tearDown(Get.reset);

  group('screen', () {
    Future<FakeScheduledRepo> pump(
      WidgetTester tester,
      FakeScheduledRepo repo,
    ) async {
      useSurface(tester);
      await tester.pumpWidget(
        arsbTestApp(
          ScheduledRidesScreen(repository: repo),
          dark: true,
          scaffold: false,
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets(
      'Available: day chips, rows, airport tag; Reserve confirms first',
      (tester) async {
        final repo = await pump(
          tester,
          FakeScheduledRepo(
            board: ScheduledBoard(
              items: [ScheduledRow.fromJson(scheduledRowJson(airport: true))!],
            ),
          ),
        );
        expect(find.text('Today'), findsOneWidget);
        expect(find.text('Tomorrow'), findsOneWidget);
        final chips = tester.widget<ScheduledDayChips>(
          find.byType(ScheduledDayChips),
        );
        expect(chips.days, hasLength(7), reason: 'today + the next 6 days');
        expect(find.text('Kitsilano → YVR Airport'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('scheduled-airport-tag')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('scheduled-reserve-r1')));
        await tester.pumpAndSettle();
        final row = ScheduledRow.fromJson(scheduledRowJson())!;
        expect(
          find.text(
            'Be online by ${row.onlineByLabel(now: scheduledNow)} to keep this pickup.',
          ),
          findsOneWidget,
        );
        expect(repo.calls.where((c) => c.startsWith('reserve')), isEmpty);
        await tester.tap(find.byKey(const ValueKey('scheduled-confirm-yes')));
        await tester.pumpAndSettle();
        expect(repo.calls, contains('reserve r1'));
        expect(notices.single, startsWith('ok|Pickup reserved|'));

        await tester.tap(find.byKey(const ValueKey('scheduled-day-1')));
        await tester.pumpAndSettle();
        final tomorrow = ScheduledRidesRepository.dayParam(
          DateTime(
            scheduledNow.toLocal().year,
            scheduledNow.toLocal().month,
            scheduledNow.toLocal().day + 1,
          ),
        );
        expect(repo.calls, contains('available $tomorrow'));
      },
    );

    testWidgets('a 409 shows its plain message', (tester) async {
      final repo =
          FakeScheduledRepo(
              board: ScheduledBoard(
                items: [ScheduledRow.fromJson(scheduledRowJson())!],
              ),
            )
            ..reserveResult = ScheduledResult.fail(
              ScheduledRidesRepository.messageFor('RESERVATION_TAKEN'),
              code: 'RESERVATION_TAKEN',
            );
      await pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('scheduled-reserve-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('scheduled-confirm-yes')));
      await tester.pumpAndSettle();
      expect(
        notices.single,
        "err|Couldn't reserve|Another driver just reserved this ride.",
      );
    });

    testWidgets('empty states on both tabs', (tester) async {
      await pump(tester, FakeScheduledRepo());
      expect(
        find.byKey(const ValueKey('scheduled-available-empty')),
        findsOneWidget,
      );
      await tester.tap(find.text('My pickups'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('scheduled-mine-empty')),
        findsOneWidget,
      );
    });

    Future<String> releaseMessage(
      WidgetTester tester,
      Duration inFuture,
    ) async {
      final repo = FakeScheduledRepo(
        mineRows: [
          ScheduledRow.fromJson(
            scheduledRowJson(inFuture: inFuture, mine: true),
          )!,
        ],
      );
      await pump(tester, repo);
      await tester.tap(find.text('My pickups (1)'));
      await tester.pumpAndSettle();
      final row = repo.mineRows.single;
      expect(
        find.text('Go online by ${row.onlineByLabel(now: scheduledNow)}'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('scheduled-release-r1')));
      await tester.pumpAndSettle();
      final text = tester
          .widget<Text>(find.byKey(const ValueKey('scheduled-confirm-message')))
          .data!;
      await tester.tap(find.byKey(const ValueKey('scheduled-confirm-yes')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('release r1'));
      return text;
    }

    testWidgets('Release within 2 h warns about a late release', (
      tester,
    ) async {
      expect(
        await releaseMessage(tester, const Duration(minutes: 90)),
        ScheduledRidesScreen.lateReleaseWarning,
      );
    });

    testWidgets('Release earlier than that has no warning', (tester) async {
      expect(
        await releaseMessage(tester, const Duration(hours: 6)),
        'The ride goes back to other drivers.',
      );
    });

    testWidgets(
      'paused: the banner shows, strikes too, and Reserve does nothing',
      (tester) async {
        final until = scheduledNow.add(const Duration(days: 9));
        final repo = await pump(
          tester,
          FakeScheduledRepo(
            board: ScheduledBoard(
              items: [ScheduledRow.fromJson(scheduledRowJson())!],
              pausedUntil: until,
              strikes: 3,
            ),
          ),
        );
        expect(
          find.byKey(const ValueKey('scheduled-paused-banner')),
          findsOneWidget,
        );
        expect(find.text(scheduledPausedMessage(until)), findsOneWidget);
        expect(
          find.text('3 late releases in the last 14 days.'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('scheduled-reserve-r1')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('scheduled-confirm-yes')),
          findsNothing,
        );
        expect(repo.calls.where((c) => c.startsWith('reserve')), isEmpty);
      },
    );

    testWidgets('no banner when not paused and no strikes; a push re-reads', (
      tester,
    ) async {
      final repo = await pump(tester, FakeScheduledRepo());
      expect(
        find.byKey(const ValueKey('scheduled-paused-banner')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('scheduled-strikes')), findsNothing);
      final before = repo.calls.length;
      ScheduledRidePush.handle({
        'type': 'scheduled_ride_cancelled',
        'ride_id': 'r1',
      }, opened: false);
      ScheduledRidePush.notice = (_, _, _) {};
      await tester.pumpAndSettle();
      expect(repo.calls.length, before + 2, reason: 'available + mine again');
    });
  });

  group('entry gate', () {
    Future<void> pumpGate(WidgetTester tester) async {
      useSurface(tester);
      await tester.pumpWidget(
        arsbTestApp(
          ScheduledRidesGate(builder: (_) => const Text('Scheduled rides')),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('flag off (or an older server): no entry', (tester) async {
      ClientConfigService.fetcher = () async => const {
        'trip_issues_enabled': true,
      };
      await pumpGate(tester);
      expect(find.text('Scheduled rides'), findsNothing);
    });

    testWidgets('flag on: the entry shows, and hides again when switched off', (
      tester,
    ) async {
      ClientConfigService.fetcher = () async => const {
        'scheduled_reservations_enabled': true,
      };
      await pumpGate(tester);
      expect(find.text('Scheduled rides'), findsOneWidget);
      ScheduledReservationsFlag.I.apply(false);
      await tester.pump();
      expect(find.text('Scheduled rides'), findsNothing);
    });
  });
}
