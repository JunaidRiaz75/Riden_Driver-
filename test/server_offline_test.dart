// The server takes a driver offline by itself (left the licensed
// jurisdiction, or the 14 h HOS limit): the `presence_offline` socket event,
// or — belt and braces — a heartbeat answering `is_online: false`. The app
// flips offline like the Go Offline tap (flag, polling, heartbeat) WITHOUT
// posting /presence/offline again, and shows the server's words. Never
// mid-ride. Go-online 403 OUTSIDE_JURISDICTION / LOCATION_REQUIRED show the
// message verbatim; LOCATION_REQUIRED offers the location settings.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/home/home.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/hos_api.dart';
import 'package:riden_driver_app/services/server_offline_service.dart';
import 'package:riden_driver_app/widgets/go_online_blocked_dialog.dart';

import 'support/device_harness.dart';

const _jurisdictionMsg =
    "You're outside your licensed area (Manitoba). Go online once you're "
    'back inside.';
const _hosMsg =
    "You've reached the 14-hour on-duty limit and have been taken offline. "
    'You can go online again after 8 consecutive hours off duty.';

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  var online = true;
  var rideActive = false;
  var flips = 0;
  final svc = ServerOfflineService.I;

  setUp(() {
    online = true;
    rideActive = false;
    flips = 0;
    svc.reset();
    ServerOfflineService.isOnline = () => online;
    ServerOfflineService.rideActive = () => rideActive;
    ServerOfflineService.onRideScreen = null;
    ServerOfflineService.goOfflineLocally = () async {
      flips++;
      online = false;
    };
  });

  group('presence_offline socket event', () {
    test('OUTSIDE_JURISDICTION: offline once, with the server words', () async {
      DriverSocketService.I.handleFrameForTest({
        'event': 'presence_offline',
        'reason': 'OUTSIDE_JURISDICTION',
        'message': _jurisdictionMsg,
      });
      await Future<void>.delayed(Duration.zero);
      expect(flips, 1);
      final n = svc.notice.value!;
      expect(n.reason, 'OUTSIDE_JURISDICTION');
      expect(n.message, _jurisdictionMsg);
      expect(n.title, "You're outside your area");
      expect(n.source, ServerOfflineSource.socket);
    });

    test('HOS_LIMIT_REACHED: same flip, HOS title', () async {
      final took = await svc.onSocketFrame({
        'event': 'presence_offline',
        'reason': 'HOS_LIMIT_REACHED',
        'message': _hosMsg,
      });
      expect(took, isTrue);
      expect(flips, 1);
      expect(svc.notice.value!.title, 'Driving limit reached');
      expect(svc.notice.value!.message, _hosMsg);
    });

    test('no message: the generic line', () async {
      await svc.onSocketFrame({'event': 'presence_offline'});
      expect(svc.notice.value!.message, ServerOfflineNotice.generic);
      expect(svc.notice.value!.title, "You're offline");
    });

    test('already offline: nothing flips, no message', () async {
      online = false;
      final took = await svc.onSocketFrame({
        'reason': 'OUTSIDE_JURISDICTION',
        'message': _jurisdictionMsg,
      });
      expect(took, isFalse);
      expect(flips, 0);
      expect(svc.notice.value, isNull);
    });

    test('a second signal after the flip does nothing', () async {
      await svc.onSocketFrame({'reason': 'HOS_LIMIT_REACHED'});
      final first = svc.notice.value;
      await svc.onHeartbeatOffline({'success': true, 'is_online': false});
      expect(flips, 1);
      expect(svc.notice.value, same(first));
    });

    test('never during an active ride: held, not applied', () async {
      rideActive = true;
      final took = await svc.onSocketFrame({
        'reason': 'OUTSIDE_JURISDICTION',
        'message': _jurisdictionMsg,
      });
      expect(took, isFalse);
      expect(flips, 0);
      expect(svc.notice.value, isNull);
      expect(svc.held?.message, _jurisdictionMsg);
    });

    test('never over a ride screen (offer, rating…) either', () async {
      ServerOfflineService.onRideScreen = () => true;
      expect(await svc.onSocketFrame({'reason': 'HOS_LIMIT_REACHED'}), isFalse);
      expect(flips, 0);
    });

    test('held during a ride, then the heartbeat says offline after it: '
        'the held words are shown', () async {
      rideActive = true;
      await svc.onSocketFrame({
        'reason': 'OUTSIDE_JURISDICTION',
        'message': _jurisdictionMsg,
      });
      rideActive = false;
      final took = await svc.onHeartbeatOffline({
        'success': true,
        'is_online': false,
      });
      expect(took, isTrue);
      expect(flips, 1);
      expect(svc.notice.value!.message, _jurisdictionMsg);
      expect(svc.notice.value!.source, ServerOfflineSource.heartbeat);
      expect(svc.held, isNull);
    });
  });

  group('heartbeat is_online:false', () {
    late Wire wire;
    final seen = <Map<String, dynamic>>[];

    setUp(() {
      resetDeviceState();
      Get.reset();
      wire = Wire();
      seen.clear();
      HosApi.onServerOffline = (body) async => seen.add(body);
    });
    tearDown(() {
      HosApi.onServerOffline = (body) =>
          ServerOfflineService.I.onHeartbeatOffline(body);
      Get.reset();
    });

    Future<void> beat(Object? body, [int status = 200]) =>
        withServer(wire, (_) => json(body, status), () async {
          Get.put(AuthController()).token.value = 'tok';
          await HosApi.heartbeatOnce(49.9, -97.1);
        });

    test('is_online false: handed to the take-offline path', () async {
      await beat({'success': true, 'is_online': false});
      expect(wire.to('POST /driver-rides/presence/heartbeat'), hasLength(1));
      expect(seen, hasLength(1));
      expect(seen.single['is_online'], false);
    });

    test('is_online true, or an older server without it: nothing', () async {
      await beat({'success': true, 'is_online': true});
      await beat({'success': true});
      expect(seen, isEmpty);
    });

    test('an error status is not "offline"', () async {
      await beat({'is_online': false}, 500);
      expect(seen, isEmpty);
    });

    test('generic message when the heartbeat has no reason', () async {
      HosApi.onServerOffline = (body) =>
          ServerOfflineService.I.onHeartbeatOffline(body);
      await beat({'success': true, 'is_online': false});
      expect(flips, 1);
      expect(svc.notice.value!.message, ServerOfflineNotice.generic);
    });

    test('the real local flip never posts /presence/offline', () async {
      ServerOfflineService.isOnline = () =>
          Get.find<AuthController>().isOnline.value;
      ServerOfflineService.goOfflineLocally = () async {
        HosApi.stopHeartbeat();
        await Get.find<AuthController>().setOnlineStatus(false);
      };
      HosApi.onServerOffline = (body) =>
          ServerOfflineService.I.onHeartbeatOffline(body);
      await withServer(
        wire,
        (_) => json({'success': true, 'is_online': false}),
        () async {
          final auth = Get.put(AuthController());
          // Let onInit's restore from prefs land first.
          await Future<void>.delayed(const Duration(milliseconds: 20));
          auth.token.value = 'tok';
          auth.isOnline.value = true;
          await HosApi.heartbeatOnce(49.9, -97.1);
          expect(auth.isOnline.value, isFalse);
        },
      );
      expect(wire.to('POST /driver-rides/presence/offline'), isEmpty);
      expect(svc.notice.value, isNotNull);
    });
  });

  group('home screen state after the flip', () {
    test('online / moving / home options become offline', () {
      for (final s in [
        DriverState.online,
        DriverState.moving,
        DriverState.homeOptions,
      ]) {
        final r = serverOfflineStates(s, DriverState.moving);
        expect(r.state, DriverState.offline, reason: '$s');
        expect(r.previous, DriverState.offline, reason: '$s');
      }
    });

    test('a menu screen stays open but returns to offline', () {
      final r = serverOfflineStates(DriverState.earnings, DriverState.online);
      expect(r.state, DriverState.earnings);
      expect(r.previous, DriverState.offline);
      final m = serverOfflineStates(DriverState.menu, null);
      expect(m.previous, DriverState.offline);
    });

    test('ride screens are never touched', () {
      for (final s in [
        DriverState.requesting,
        DriverState.arriving,
        DriverState.pickup,
        DriverState.activeRide,
        DriverState.review,
        DriverState.rating,
      ]) {
        final r = serverOfflineStates(s, DriverState.online);
        expect(r.state, s);
        expect(r.previous, DriverState.online);
      }
      final menuOverRide = serverOfflineStates(
        DriverState.menu,
        DriverState.activeRide,
      );
      expect(menuOverRide.previous, DriverState.activeRide);
    });
  });

  group('go-online 403 jurisdiction codes', () {
    String body(String code, String message) =>
        '{"detail":{"code":"$code","message":"$message",'
        '"jurisdiction_name":"Manitoba"}}';

    test('OUTSIDE_JURISDICTION: verbatim, snackbar (no dialog, no fix)', () {
      final r = GoOnlineRefusal.forbidden(
        body('OUTSIDE_JURISDICTION', _jurisdictionMsg),
      );
      expect(r.code, GoOnlineRefusal.outsideJurisdiction);
      expect(r.message, _jurisdictionMsg);
      expect(r.isGate, isFalse);
      expect(r.fix, GoOnlineFix.none);
      expect(r.carNotice, "Can't go online: outside your licensed area");
    });

    test('LOCATION_REQUIRED: verbatim, dialog with location settings', () {
      final r = GoOnlineRefusal.forbidden(
        body('LOCATION_REQUIRED', 'Turn on location to go online.'),
      );
      expect(r.message, 'Turn on location to go online.');
      expect(r.isGate, isTrue);
      expect(r.fix, GoOnlineFix.openLocationSettings);
      expect(r.fixLabel, 'Open location settings');
    });

    test('no message: our fallback line', () {
      expect(
        GoOnlineRefusal.forbidden(
          '{"detail":{"code":"LOCATION_REQUIRED"}}',
        ).message,
        'Turn on location to go online.',
      );
      expect(
        GoOnlineRefusal.forbidden(
          '{"detail":{"code":"OUTSIDE_JURISDICTION"}}',
        ).message,
        contains('outside your licensed area'),
      );
    });

    testWidgets('LOCATION_REQUIRED dialog resolves to location settings', (
      tester,
    ) async {
      final refusal = GoOnlineRefusal.forbidden(
        body('LOCATION_REQUIRED', 'Turn on location to go online.'),
      );
      GoOnlineFix? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async =>
                  chosen = await showGoOnlineBlockedDialog(ctx, refusal),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('Turn on location to go online.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('go-online-blocked-fix')));
      await tester.pumpAndSettle();
      expect(chosen, GoOnlineFix.openLocationSettings);
    });
  });
}
