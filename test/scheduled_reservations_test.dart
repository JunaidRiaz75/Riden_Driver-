// Scheduled-ride reservations (scheduled_contract.md, "Driver app"): the
// strict client flag (only JSON true; missing = nothing new shown), the
// ScheduledRow / board parsing, the four routes against a scripted server,
// the plain 409 messages, the late-release rule, and the four driver pushes.
// The screen and the flag-gated entry: scheduled_rides_screen_test.dart.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/scheduled_reservations_flag.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/scheduled_row.dart';
import 'package:riden_driver_app/screens/scheduled_rides/scheduled_rides_screen.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/services/scheduled_ride_push.dart';
import 'package:riden_driver_app/services/scheduled_rides_repository.dart';

import 'support/arsb_test_app.dart';
import 'support/device_harness.dart';
import 'support/scheduled_fakes.dart';

const _scheduledPath = '/driver-rides/scheduled';
const _minePath = '/driver-rides/scheduled/mine';
String _reservePath(String id) => '/driver-rides/$id/reserve';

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

  group('client flag', () {
    test('only a literal true is on; missing / odd values are off', () {
      expect(
        ClientConfig.parse({
          'scheduled_reservations_enabled': true,
        }).scheduledReservations,
        isTrue,
      );
      for (final v in [
        'true',
        1,
        null,
        false,
        const {'on': true},
      ]) {
        expect(
          ClientConfig.parse({
            'scheduled_reservations_enabled': v,
          }).scheduledReservations,
          isFalse,
          reason: '$v',
        );
      }
      expect(
        ClientConfig.parse(const {
          'routing_base_url': 'https://x.example',
        }).scheduledReservations,
        isFalse,
        reason: 'an older server sends no key',
      );
      expect(ScheduledReservationsFlag.enabledFrom(null), isFalse);
    });

    test(
      'a good answer turns it on; a failed fetch leaves it as it was',
      () async {
        ClientConfigService.fetcher = () async => {
          'scheduled_reservations_enabled': true,
        };
        await ClientConfigService.I.refresh();
        expect(ScheduledReservationsFlag.I.enabled, isTrue);

        ClientConfigService.I.resetForTests();
        ScheduledReservationsFlag.I.resetForTests();
        ClientConfigService.fetcher = () async => throw StateError('503');
        await ClientConfigService.I.refresh();
        expect(
          ScheduledReservationsFlag.I.enabled,
          isFalse,
          reason: 'never on without an answer',
        );

        ClientConfigService.I.resetForTests();
        ClientConfigService.fetcher = () async => const {
          'drive_report_enabled': true,
        };
        await ClientConfigService.I.refresh();
        expect(ScheduledReservationsFlag.I.enabled, isFalse);
      },
    );

    test('a route 404 turns it off for the session', () {
      ScheduledReservationsFlag.I.apply(true);
      ScheduledReservationsFlag.I.markUnavailable();
      ScheduledReservationsFlag.I.apply(true);
      expect(ScheduledReservationsFlag.I.enabled, isFalse);
    });
  });

  group('ScheduledRow parsing', () {
    test('reads every contract field', () {
      final r = ScheduledRow.fromJson(
        scheduledRowJson(airport: true, mine: true),
      )!;
      expect(r.rideId, 'r1');
      expect(r.scheduledAt, scheduledNow.add(const Duration(hours: 5)));
      expect(
        r.onlineBy,
        scheduledNow.add(const Duration(hours: 4, minutes: 30)),
      );
      expect(r.pickup.area, 'Kitsilano');
      expect(r.dropoff.lat, 49.19);
      expect(r.routeLabel, 'Kitsilano → YVR Airport');
      expect(r.tripLabel, '14.3 km · 24 min');
      expect(r.earningLabel, contains('31.50'));
      expect(r.rideType, 'Standard');
      expect(r.isAirport, isTrue);
      expect(r.reservedByMe, isTrue);
    });

    test('online_by missing = 30 min before pickup; numbers as strings', () {
      final json = scheduledRowJson()
        ..remove('online_by')
        ..['estimated_distance_km'] = '3.0'
        ..['stop_count'] = 2;
      final r = ScheduledRow.fromJson(json)!;
      expect(r.onlineBy, r.scheduledAt.subtract(const Duration(minutes: 30)));
      expect(r.tripLabel, '3.0 km · 24 min · 2 stops');
    });

    test('rows without id or time are dropped; the rest sorted by time', () {
      final rows = ScheduledRow.listFrom({
        'items': [
          scheduledRowJson(id: 'late', inFuture: const Duration(hours: 9)),
          {'ride_id': '', 'scheduled_at': scheduledNow.toIso8601String()},
          {'ride_id': 'x', 'scheduled_at': 'soon'},
          'junk',
          scheduledRowJson(id: 'early', inFuture: const Duration(hours: 1)),
        ],
      });
      expect(rows.map((r) => r.rideId), ['early', 'late']);
      expect(ScheduledRow.listFrom(null), isEmpty);
    });

    test('board: paused_until, strikes, max_reservations', () {
      final b = ScheduledBoard.fromJson({
        'items': [scheduledRowJson()],
        'paused_until': '2026-11-20T18:00:00Z',
        'strikes': 3,
        'max_reservations': 8,
      });
      expect(b.items, hasLength(1));
      expect(b.isPaused(scheduledNow), isTrue);
      expect(b.isPaused(DateTime.utc(2026, 11, 21)), isFalse);
      expect(b.strikes, 3);
      expect(b.maxReservations, 8);
      final plain = ScheduledBoard.fromJson({'items': []});
      expect(plain.isPaused(scheduledNow), isFalse);
      expect(plain.strikes, 0);
    });
  });

  group('late-release rule', () {
    test('2 hours or less before pickup is late', () {
      ScheduledRow at(Duration d) =>
          ScheduledRow.fromJson(scheduledRowJson(inFuture: d))!;
      expect(
        at(const Duration(hours: 2, minutes: 1)).isLateRelease(scheduledNow),
        isFalse,
      );
      expect(at(const Duration(hours: 2)).isLateRelease(scheduledNow), isTrue);
      expect(
        at(const Duration(minutes: 40)).isLateRelease(scheduledNow),
        isTrue,
      );
    });
  });

  group('409 messages', () {
    test('each code has plain copy', () {
      final m = ScheduledRidesRepository.messageFor;
      expect(m('RESERVATION_TAKEN'), 'Another driver just reserved this ride.');
      expect(
        m('RESERVATION_CLOSED'),
        'This ride is too close to pickup to reserve.',
      );
      expect(
        m('RESERVATION_CONFLICT'),
        'You already have a pickup around that time.',
      );
      expect(
        m('RESERVATION_LIMIT'),
        "You've reached the most pickups you can reserve.",
      );
      expect(
        m('VEHICLE_NOT_ELIGIBLE'),
        "Your active vehicle can't take this ride type.",
      );
      expect(
        m('RESERVATIONS_PAUSED', pausedUntil: DateTime.utc(2026, 11, 24, 18)),
        startsWith('Reserving is paused until '),
      );
      expect(
        m('RESERVATIONS_PAUSED', pausedUntil: DateTime.utc(2026, 11, 24, 18)),
        endsWith(' after too many late releases.'),
      );
      expect(
        m('SOMETHING_NEW', serverMessage: 'Server says no'),
        'Server says no',
      );
      expect(m(null), ScheduledRidesRepository.genericReserveMessage);
    });
  });

  group('the four routes', () {
    late Wire wire;
    const repo = ScheduledRidesRepository();

    setUp(() {
      wire = Wire();
      Get.put(AuthController()).token.value = 'tok';
    });

    test('GET scheduled?day= and mine parse; bearer token sent', () async {
      final res = await withServer(
        wire,
        (r) {
          if (r.url.path == _minePath) {
            return json({
              'items': [scheduledRowJson(mine: true)],
            });
          }
          return json({
            'items': [scheduledRowJson()],
            'strikes': 1,
            'max_reservations': 8,
          });
        },
        () async {
          final board = await repo.available(day: DateTime(2026, 11, 14));
          final mine = await repo.mine();
          return (board, mine);
        },
      );
      final get = wire.to('GET $_scheduledPath').single;
      expect(get.url.queryParameters, {'day': '2026-11-14'});
      expect(get.headers['Authorization'], 'Bearer tok');
      expect(res.$1.value!.items.single.rideId, 'r1');
      expect(res.$1.value!.strikes, 1);
      expect(res.$2.value!.single.reservedByMe, isTrue);
    });

    test('POST reserve returns the row', () async {
      final res = await withServer(
        wire,
        (_) => json(scheduledRowJson(mine: true)),
        () => repo.reserve('r1'),
      );
      expect(wire.to('POST ${_reservePath('r1')}'), hasLength(1));
      expect(res.ok, isTrue);
      expect(res.value!.reservedByMe, isTrue);
    });

    test(
      'POST reserve 409s map to plain messages (detail or top level)',
      () async {
        for (final code in [
          'RESERVATION_TAKEN',
          'RESERVATION_CLOSED',
          'RESERVATION_CONFLICT',
          'RESERVATION_LIMIT',
          'VEHICLE_NOT_ELIGIBLE',
        ]) {
          final nested = await withServer(
            wire,
            (_) => json({
              'detail': {'code': code, 'message': 'raw'},
            }, 409),
            () => repo.reserve('r1'),
          );
          expect(nested.ok, isFalse);
          expect(nested.code, code);
          expect(nested.message, ScheduledRidesRepository.messageFor(code));
          final flat = await withServer(
            wire,
            (_) => json({'code': code, 'message': 'raw'}, 409),
            () => repo.reserve('r1'),
          );
          expect(flat.message, ScheduledRidesRepository.messageFor(code));
        }
        final paused = await withServer(
          wire,
          (_) => json({
            'detail': {
              'code': 'RESERVATIONS_PAUSED',
              'message': 'paused',
              'paused_until': '2026-11-24T18:00:00Z',
            },
          }, 409),
          () => repo.reserve('r1'),
        );
        expect(
          paused.message,
          scheduledPausedMessage(DateTime.utc(2026, 11, 24, 18)),
        );
      },
    );

    test('DELETE reserve reports the strike', () async {
      final late = await withServer(
        wire,
        (_) => json({'released': true, 'strike': true}),
        () => repo.release('r1'),
      );
      expect(wire.to('DELETE ${_reservePath('r1')}'), hasLength(1));
      expect(late.value!.strike, isTrue);
      final early = await withServer(
        wire,
        (_) => json({'released': true, 'strike': false}),
        () => repo.release('r1'),
      );
      expect(early.value!.strike, isFalse);
    });

    test(
      'a route 404 (feature off) hides the entry; network errors are plain',
      () async {
        ScheduledReservationsFlag.I.apply(true);
        final res = await withServer(
          wire,
          (_) => json({'detail': 'Not Found'}, 404),
          () => repo.available(),
        );
        expect(res.unavailable, isTrue);
        expect(ScheduledReservationsFlag.I.enabled, isFalse);

        final net = await withServer(
          wire,
          (_) => throw http.ClientException('offline'),
          () => repo.release('r1'),
        );
        expect(net.message, ScheduledRidesRepository.networkMessage);
      },
    );
  });

  group('pushes', () {
    late List<String> shown;
    late int opens;

    setUp(() {
      shown = [];
      opens = 0;
      ScheduledRidePush.notice = (kind, t, m) => shown.add('$kind|$t|$m');
      ScheduledRidePush.openScreen = () => opens++;
    });

    test('the four kinds are handled; others are not', () {
      for (final k in ScheduledRidePush.kinds) {
        expect(
          ScheduledRidePush.handle({
            'type': k,
            'ride_id': 'r-$k',
          }, opened: false),
          isTrue,
        );
      }
      expect(shown, hasLength(4));
      expect(
        ScheduledRidePush.handle({
          'type': 'ride_offer',
          'ride_id': 'x',
        }, opened: false),
        isFalse,
      );
    });

    test(
      'foreground: the push text wins, else plain default copy; one notice per push',
      () {
        final changes = ScheduledRidePush.changes.value;
        ScheduledRidePush.handle(
          {'type': 'scheduled_go_online', 'ride_id': 'r1'},
          opened: false,
          title: 'Go online',
          body: 'Your 3:40 PM pickup is soon.',
        );
        ScheduledRidePush.handle(
          {'type': 'scheduled_go_online', 'ride_id': 'r1'},
          opened: false,
          title: 'Go online',
          body: 'Your 3:40 PM pickup is soon.',
        );
        expect(shown, [
          'scheduled_go_online|Go online|Your 3:40 PM pickup is soon.',
        ]);
        expect(ScheduledRidePush.changes.value, changes + 2);

        final at = scheduledNow.add(const Duration(minutes: 45));
        final copy = ScheduledRidePush.copyFor('scheduled_go_online', {
          'scheduled_at': at.toIso8601String(),
        }, now: scheduledNow);
        expect(copy.title, 'Go online for your pickup');
        expect(copy.message, startsWith('Go online by '));
        expect(
          ScheduledRidePush.copyFor(
            'scheduled_reservation_lost',
            const {},
          ).title,
          'Pickup released',
        );
        expect(
          ScheduledRidePush.copyFor('scheduled_time_changed', const {}).title,
          'Pickup time changed',
        );
        expect(
          ScheduledRidePush.copyFor('scheduled_ride_cancelled', const {}).title,
          'Pickup cancelled',
        );
        expect(opens, 0);
      },
    );

    test('a tap (or a bell row) opens Scheduled rides', () {
      ScheduledRidePush.handle({
        'type': 'scheduled_time_changed',
        'ride_id': 'r1',
      }, opened: true);
      expect(opens, 1);
      expect(shown, isEmpty);
      expect(
        NotificationRouter.openFromData({
          'type': 'scheduled_reservation_lost',
          'ride_id': 'r2',
        }),
        isTrue,
      );
      expect(opens, 2);
    });
  });
}
