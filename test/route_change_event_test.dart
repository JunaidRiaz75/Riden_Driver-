// One rider route change = one banner, however many ways it arrives: the
// driver frame and the ride broadcast, the destination_changed alias, the FCM
// push and the poll's catch-up. Also the stop model the stop list reads.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/route_change_event.dart';
import 'package:riden_driver_app/services/route_change_inbox.dart';
import 'package:riden_driver_app/services/waybill_repository.dart';
import 'package:riden_driver_app/widgets/route_change_banner.dart';

import 'support/arsb_test_app.dart';

void main() {
  late DateTime now;
  late RouteChangeGate gate;

  setUp(() {
    now = DateTime(2026, 10, 9, 12);
    gate = RouteChangeGate(now: () => now);
  });

  Map<String, dynamic> f(String type, {Object? count, String ride = 'r1'}) => {
    'event': 'ride_route_updated',
    'ride_id': ride,
    'change_type': type,
    'route_change_count': ?count,
    'driver_earning_estimate': 20,
    'stops': const [],
  };

  group('RouteChangeKind', () {
    test('change_type, the push kind and the alias', () {
      expect(
        RouteChangeKind.of({'change_type': 'stop_added'}).headline,
        'Rider added a stop',
      );
      expect(
        RouteChangeKind.of({'kind': 'stop_removed'}).headline,
        'Rider removed a stop',
      );
      expect(
        RouteChangeKind.of({'type': 'destination_changed'}).headline,
        'New destination',
      );
      expect(
        RouteChangeKind.of({'change_type': 'something_new'}).headline,
        'Route updated',
      );
    });
  });

  group('RouteChangeGate', () {
    test('a versioned frame twice: announced once', () {
      expect(
        gate.decide(f('stop_added', count: 1), RouteChangeSource.frame),
        RouteChangeDecision.announce,
      );
      expect(
        gate.decide(f('stop_added', count: 1), RouteChangeSource.frame),
        RouteChangeDecision.drop,
      );
    });

    test('two real changes back to back (new versions) are both announced', () {
      gate.decide(f('stop_added', count: 1), RouteChangeSource.frame);
      now = now.add(const Duration(seconds: 3));
      expect(
        gate.decide(f('stop_added', count: 2), RouteChangeSource.frame),
        RouteChangeDecision.announce,
      );
    });

    test(
      'an unversioned copy is dropped; after the window it is new again',
      () {
        expect(
          gate.decide(f('stop_removed'), RouteChangeSource.frame),
          RouteChangeDecision.announce,
        );
        expect(
          gate.decide(f('stop_removed'), RouteChangeSource.frame),
          RouteChangeDecision.drop,
        );
        now = now.add(const Duration(minutes: 1));
        expect(
          gate.decide(f('stop_removed'), RouteChangeSource.frame),
          RouteChangeDecision.announce,
        );
      },
    );

    test('push or poll right after a frame: refresh only', () {
      gate.decide(f('destination_changed', count: 3), RouteChangeSource.frame);
      expect(
        gate.decide({
          'ride_id': 'r1',
          'kind': 'destination_changed',
        }, RouteChangeSource.push),
        RouteChangeDecision.refreshOnly,
      );
      expect(
        gate.decide({
          'ride_id': 'r1',
          'route_change_count': 3,
        }, RouteChangeSource.poll),
        RouteChangeDecision.refreshOnly,
      );
    });

    test('the frame after a push (socket reconnected): refresh only', () {
      expect(
        gate.decide({
          'ride_id': 'r1',
          'kind': 'stop_added',
        }, RouteChangeSource.push),
        RouteChangeDecision.announce,
      );
      expect(
        gate.decide(f('stop_added'), RouteChangeSource.frame),
        RouteChangeDecision.refreshOnly,
      );
    });

    test('other rides are independent; no ride id is dropped', () {
      gate.decide(f('stop_added', count: 1), RouteChangeSource.frame);
      expect(
        gate.decide(
          f('stop_added', count: 1, ride: 'r2'),
          RouteChangeSource.frame,
        ),
        RouteChangeDecision.announce,
      );
      expect(
        gate.decide({'change_type': 'stop_added'}, RouteChangeSource.frame),
        RouteChangeDecision.drop,
      );
    });

    test('route_changes length or the last change time are versions too', () {
      final a = RouteChangeGate.frameKey({
        'ride_id': 'r',
        'route_changes': [1, 2],
      });
      final b = RouteChangeGate.frameKey({
        'ride_id': 'r',
        'route_change': {'at': '2026-10-09T10:00:00Z'},
      });
      expect(a, 'v|r|n2');
      expect(b, startsWith('v|r|t'));
    });
  });

  group('RouteChangeInbox', () {
    tearDown(RouteChangeInbox.I.resetForTests);

    test(
      'the alias gets change_type filled in, and the announce flag passes through',
      () {
        final got = <(Map<String, dynamic>, bool)>[];
        RouteChangeInbox.I.sink = (p, a) => got.add((p, a));
        RouteChangeInbox.I.receive({
          'type': 'destination_changed',
          'ride_id': 'r1',
        }, RouteChangeSource.push);
        expect(got.single.$1['change_type'], 'destination_changed');
        expect(got.single.$2, isTrue);
        RouteChangeInbox.I.receive({
          'event': 'ride_route_updated',
          'ride_id': 'r1',
          'change_type': 'destination_changed',
        }, RouteChangeSource.frame);
        expect(got.last.$2, isFalse);
      },
    );
  });

  group('RideStopModel', () {
    test(
      'statuses: departed and the older completed are done; skipped too',
      () {
        RideStopModel s(String st) =>
            RideStopModel.fromJson({'address': 'a', 'status': st});
        expect(s('departed').isDone, isTrue);
        expect(s('completed').isDone, isTrue);
        expect(s('skipped').isDone, isTrue);
        expect(s('skipped').statusLabel, 'Skipped');
        expect(s('arrived').isCurrent, isTrue);
        expect(s('pending').isPending, isTrue);
        expect(s('pending').statusLabel, 'Pending');
      },
    );

    test('nextStopIndex skips over skipped stops', () {
      final b = BookingModel.fromJson({
        'id': 'r',
        'status': 'started',
        'stops': [
          {
            'id': 'a',
            'address': 'a',
            'status': 'skipped',
            'skip_reason': 'Other',
          },
          {'id': 'b', 'address': 'b', 'status': 'pending'},
        ],
      });
      expect(b.nextStopIndex, 1);
      expect(b.stops.first.skipReason, 'Other');
    });

    test('the waybill lists stops (top level or inside ride)', () {
      final top = WaybillResult(
        data: {
          'stops': [
            {'address': '5 First Ave', 'status': 'skipped'},
          ],
        },
      );
      expect(top.stops.single.statusLabel, 'Skipped');
      final inner = WaybillResult(
        data: {
          'ride': {
            'stops': [
              {'address': '5 First Ave', 'status': 'departed'},
            ],
          },
        },
      );
      expect(inner.stops.single.statusLabel, 'Done');
      expect(const WaybillResult(data: {}).stops, isEmpty);
    });
  });

  group('banner', () {
    testWidgets('headline, detail and close', (tester) async {
      useSurface(tester, size: const Size(320, 640));
      var closed = 0;
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            RouteChangeBanner(
              announcement: RouteChangeAnnouncement(
                rideId: 'r1',
                kind: RouteChangeKind.destinationChanged,
                detail: 'Now going to 4567 A Very Long Boulevard Name Indeed',
                at: DateTime(2026),
              ),
              onClose: () => closed++,
            ),
            textScale: 1.3,
            size: const Size(320, 640),
          ),
        ),
      );
      expect(find.text('New destination'), findsOneWidget);
      expect(find.textContaining('Now going to'), findsOneWidget);
      await tester.tap(find.byKey(const Key('route-change-banner-close')));
      expect(closed, 1);
      expect(tester.takeException(), isNull);
    });
  });
}
