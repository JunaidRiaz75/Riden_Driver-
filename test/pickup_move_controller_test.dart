// Part D on the driver's side: send → "Waiting for rider…" (90 s),
// `pickup_moved` moves the pickup (booking, navigation target, toast),
// `pickup_move_declined` / expiry → "Rider kept their pickup" with the
// no-fault cancel. 404 hides the button for that ride. The socket routes
// both events here.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/map/map_types.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/pickup_move.dart';
import 'package:riden_driver_app/models/pickup_spot.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/pickup_move_api.dart';
import 'package:riden_driver_app/services/pickup_move_controller.dart';
import 'package:riden_driver_app/widgets/pickup_move_status_card.dart';

import 'support/arsb_test_app.dart';

const _ride = 'ride-1';

BookingModel _booking() => BookingModel.fromJson({
  'id': _ride,
  'status': 'driver_assigned',
  'pickup_lat': 49.8951,
  'pickup_lng': -97.1384,
  'pickup_address': 'Portage & Main',
  'pickup_kind': 'pin',
  'pickup_note': 'By the bank',
  'driver_note': 'Booking for: Sam',
  'pickup_hazards': ['intersection'],
});

Map<String, dynamic> _request({
  String id = 'req-1',
  String created = '2026-12-02T10:00:00Z',
  String expires = '2026-12-02T10:01:30Z',
}) => {
  'id': id,
  'lat': 49.8955,
  'lng': -97.1380,
  'road': 'Main St',
  'reason': 'cant_stop',
  'note': null,
  'status': 'pending',
  'created_at': created,
  'expires_at': expires,
  'answered_at': null,
};

class _Rig {
  _Rig({bool on = true, int sendStatus = 201, int suggestStatus = 200}) {
    api = PickupMoveApi(
      get: (u) async {
        gets.add(u);
        return http.Response(
          jsonEncode({
            'hazards': ['intersection'],
            'safe_point': {
              'lat': 49.8955,
              'lng': -97.138,
              'road': 'Main St',
              'distance_m': 45,
            },
            'pickup': {'lat': 49.8951, 'lng': -97.1384},
          }),
          suggestStatus,
        );
      },
      post: (u, {body}) async {
        posts.add((u, body as String));
        return http.Response(jsonEncode(_request()), sendStatus);
      },
    );
    c = PickupMoveController(
      api: api,
      enabled: () => flag,
      currentBooking: () => booking,
      bookingChanged: () => refreshes++,
      retarget: (p) async => retargets.add(p),
      toast: (t, m) => toasts.add(m),
      reread: (id) async => rereads.add(id),
    );
    flag = on;
  }

  late final PickupMoveApi api;
  late final PickupMoveController c;
  bool flag = true;
  BookingModel? booking = _booking();
  final gets = <Uri>[];
  final posts = <(Uri, String)>[];
  final retargets = <LatLng>[];
  final toasts = <String>[];
  final rereads = <String>[];
  int refreshes = 0;
}

const _draft = PickupMoveDraft(
  lat: 49.8955,
  lng: -97.138,
  road: 'Main St',
  reason: PickupMoveReason.cantStop,
);

void main() {
  group('api', () {
    test('POST body + endpoint', () async {
      final r = _Rig();
      final res = await r.c.send(_ride, _draft);
      expect(res.status, PickupMoveSendStatus.sent);
      expect(res.request!.id, 'req-1');
      expect(
        r.posts.single.$1.path,
        endsWith('/driver-rides/ride-1/pickup-move'),
      );
      expect(jsonDecode(r.posts.single.$2), {
        'lat': 49.8955,
        'lng': -97.138,
        'road': 'Main St',
        'reason': 'cant_stop',
      });
    });

    test('long road / note are clipped to the contract limits', () {
      final body = PickupMoveDraft(
        lat: 1,
        lng: 2,
        road: 'R' * 120,
        reason: PickupMoveReason.other,
        note: 'n' * 300,
      ).toJson();
      expect((body['road'] as String).length, 80);
      expect((body['note'] as String).length, 200);
    });

    test('status codes', () {
      PickupMoveSendStatus s(int code, String body) =>
          PickupMoveApi.parseSend(code, body).status;
      String detail(String code) => jsonEncode({
        'detail': {'code': code, 'message': 'm'},
      });
      expect(
        s(422, detail('PICKUP_MOVE_TOO_FAR')),
        PickupMoveSendStatus.tooFar,
      );
      expect(
        s(409, detail('PICKUP_MOVE_PENDING')),
        PickupMoveSendStatus.pending,
      );
      expect(s(429, detail('PICKUP_MOVE_LIMIT')), PickupMoveSendStatus.limit);
      expect(
        s(404, '{"detail":"Not Found"}'),
        PickupMoveSendStatus.notSupported,
      );
      expect(s(500, '<html>'), PickupMoveSendStatus.failed);
      final f = PickupMoveApi.parseSend(403, '{"detail":"Not your ride"}');
      expect(f.status, PickupMoveSendStatus.failed);
      expect(f.message, 'Not your ride');
      // A bare-string code is understood too.
      expect(
        s(422, '{"detail":"PICKUP_MOVE_TOO_FAR"}'),
        PickupMoveSendStatus.tooFar,
      );
    });

    test('suggest parses the server answer', () async {
      final r = _Rig();
      final res = await r.c.suggest(_ride);
      expect(r.gets.single.path, endsWith('/ride-1/pickup-move/suggest'));
      expect(res.suggestion!.safePoint!.road, 'Main St');
      expect(res.suggestion!.pickupLat, 49.8951);
      expect(r.c.canAsk(_ride), isTrue);
    });
  });

  group('button availability', () {
    test('flag off: no button', () {
      final r = _Rig(on: false);
      expect(r.c.canAsk(_ride), isFalse);
    });

    test('404 on suggest hides the button for that ride only', () async {
      final r = _Rig(suggestStatus: 404);
      final res = await r.c.suggest(_ride);
      expect(res.notSupported, isTrue);
      expect(r.c.canAsk(_ride), isFalse);
      expect(r.c.canAsk('ride-2'), isTrue);
    });

    test('404 on send hides it too', () async {
      final r = _Rig(sendStatus: 404);
      final res = await r.c.send(_ride, _draft);
      expect(res.status, PickupMoveSendStatus.notSupported);
      expect(r.c.canAsk(_ride), isFalse);
    });
  });

  group('waiting → answer', () {
    test('sent: waiting with the server window; no second ask', () async {
      final r = _Rig();
      await r.c.send(_ride, _draft);
      final s = r.c.state.value;
      expect(s.phase, PickupMovePhase.waiting);
      expect(s.request!.window, const Duration(seconds: 90));
      expect(r.c.canAsk(_ride), isFalse);
    });

    test('declined frame → "kept their pickup", cancel allowed', () async {
      final r = _Rig();
      await r.c.send(_ride, _draft);
      // Another request's answer is ignored.
      r.c.onFrame({
        'event': 'pickup_move_declined',
        'ride_id': _ride,
        'request_id': 'req-0',
      });
      expect(r.c.state.value.phase, PickupMovePhase.waiting);
      r.c.onFrame({
        'event': 'pickup_move_declined',
        'ride_id': _ride,
        'request_id': 'req-1',
      });
      expect(r.c.state.value.phase, PickupMovePhase.declined);
      expect(r.c.state.value.expired, isFalse);
      expect(r.c.declinedFor(_ride), isTrue);
      expect(r.c.canAsk(_ride), isTrue, reason: 'may ask again');
      r.c.dismiss(_ride);
      expect(r.c.state.value.phase, PickupMovePhase.idle);
    });

    test('expired frame (fields under payload)', () async {
      final r = _Rig();
      await r.c.send(_ride, _draft);
      r.c.onFrame({
        'event': 'pickup_move_declined',
        'payload': {'ride_id': _ride, 'request_id': 'req-1', 'expired': true},
      });
      expect(r.c.state.value.phase, PickupMovePhase.declined);
      expect(r.c.state.value.expired, isTrue);
    });

    testWidgets('no answer in 90 s: expires locally', (tester) async {
      final r = _Rig();
      await r.c.send(_ride, _draft);
      await tester.pump(const Duration(seconds: 85));
      expect(r.c.state.value.phase, PickupMovePhase.waiting);
      await tester.pump(const Duration(seconds: 10));
      expect(r.c.state.value.phase, PickupMovePhase.declined);
      expect(r.c.state.value.expired, isTrue);
    });

    test('moved: pickup, kind, note kept, reroute, toast, re-read', () async {
      final r = _Rig();
      await r.c.send(_ride, _draft);
      r.c.onFrame({
        'event': 'pickup_moved',
        'ride_id': _ride,
        'pickup': {
          'lat': 49.8955,
          'lng': -97.138,
          'road': 'Main St',
          'kind': 'moved',
        },
      });
      await pumpEventQueue();
      final b = r.booking!;
      expect(b.pickupLat, 49.8955);
      expect(b.pickupLng, -97.138);
      expect(b.pickupAddress, 'Main St');
      expect(b.pickupSpot.kind, PickupKind.moved);
      expect(b.pickupSpot.road, 'Main St');
      expect(b.pickupSpot.note, 'By the bank');
      expect(b.pickupSpot.driverNote, 'Booking for: Sam');
      expect(b.pickupStopWarning.hasWarning, isFalse);
      expect(r.refreshes, 1);
      expect(r.retargets.single, const LatLng(49.8955, -97.138));
      expect(r.toasts.single, 'Rider is meeting you at Main St');
      expect(r.rereads.single, _ride);
      expect(r.c.state.value.phase, PickupMovePhase.moved);
    });

    test('moved for another ride (or no ride) changes nothing', () async {
      final r = _Rig();
      r.c.onFrame({
        'event': 'pickup_moved',
        'ride_id': 'ride-9',
        'pickup': {'lat': 1, 'lng': 2},
      });
      await pumpEventQueue();
      expect(r.booking!.pickupLat, 49.8951);
      expect(r.retargets, isEmpty);
      expect(r.toasts, isEmpty);
    });

    test('unnamed new spot', () async {
      final r = _Rig();
      r.c.onFrame({
        'event': 'pickup_moved',
        'ride_id': _ride,
        'pickup': {'lat': 49.8955, 'lng': -97.138, 'road': null},
      });
      await pumpEventQueue();
      expect(r.toasts.single, 'Rider is meeting you at the new spot');
      expect(r.booking!.pickupSpot.kind, PickupKind.moved);
    });
  });

  test('the driver socket routes both events to the controller', () async {
    final saved = PickupMoveController.I;
    final r = _Rig();
    PickupMoveController.I = r.c;
    addTearDown(() => PickupMoveController.I = saved);
    await r.c.send(_ride, _draft);
    DriverSocketService.I.handleFrameForTest({
      'event': 'pickup_move_declined',
      'ride_id': _ride,
      'request_id': 'req-1',
    });
    expect(r.c.state.value.phase, PickupMovePhase.declined);
    DriverSocketService.I.handleFrameForTest({
      'event': 'pickup_moved',
      'ride_id': _ride,
      'pickup': {'lat': 49.8955, 'lng': -97.138, 'road': 'Main St'},
    });
    await pumpEventQueue();
    expect(r.c.state.value.phase, PickupMovePhase.moved);
  });

  group('status card', () {
    arsbTestSetUp();

    Future<void> pump(WidgetTester tester, Widget card) async {
      useSurface(tester);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(card),
        ),
      );
      await tester.pump();
    }

    test('countdown text', () {
      expect(
        PickupMoveStatusCard.countdown(const Duration(seconds: 90)),
        '1:30',
      );
      expect(
        PickupMoveStatusCard.countdown(const Duration(milliseconds: 4100)),
        '0:05',
      );
      expect(
        PickupMoveStatusCard.countdown(const Duration(seconds: -3)),
        '0:00',
      );
    });

    testWidgets('waiting: text + countdown', (tester) async {
      final now = DateTime(2026, 12, 2, 10);
      await pump(
        tester,
        PickupMoveStatusCard(
          state: PickupMoveState(
            phase: PickupMovePhase.waiting,
            rideId: _ride,
            request: PickupMoveRequest.tryParse(_request()),
            expiresAt: now.add(const Duration(seconds: 84)),
          ),
          clock: () => now,
          onUnsafeCancel: () {},
          onDismiss: () {},
        ),
      );
      expect(find.byKey(PickupMoveStatusCard.waitingKey), findsOneWidget);
      expect(find.text('Waiting for rider…'), findsOneWidget);
      expect(find.text('Asked to meet at Main St'), findsOneWidget);
      expect(find.text('1:24'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('declined: message + no-fault cancel + close', (tester) async {
      var cancels = 0;
      var closes = 0;
      await pump(
        tester,
        PickupMoveStatusCard(
          state: const PickupMoveState(
            phase: PickupMovePhase.declined,
            rideId: _ride,
            expired: true,
          ),
          onUnsafeCancel: () => cancels++,
          onDismiss: () => closes++,
        ),
      );
      expect(find.text('Rider kept their pickup'), findsOneWidget);
      expect(find.text("Cancel — couldn't stop safely"), findsOneWidget);
      await tester.tap(find.byKey(PickupMoveStatusCard.unsafeCancelKey));
      await tester.tap(find.byKey(PickupMoveStatusCard.dismissKey));
      expect(cancels, 1);
      expect(closes, 1);
    });

    testWidgets('idle / moved: nothing', (tester) async {
      await pump(
        tester,
        PickupMoveStatusCard(
          state: const PickupMoveState(
            phase: PickupMovePhase.moved,
            rideId: _ride,
          ),
          onUnsafeCancel: () {},
          onDismiss: () {},
        ),
      );
      expect(find.byKey(PickupMoveStatusCard.waitingKey), findsNothing);
      expect(find.byKey(PickupMoveStatusCard.declinedKey), findsNothing);
    });
  });
}
