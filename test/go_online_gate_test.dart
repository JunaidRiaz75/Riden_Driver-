// Go Online refused by the server's vehicle gate (decision 3, API #210):
// POST /driver-rides/presence/online answers 403 {detail: {code, message}}
// with VEHICLE_NOT_APPROVED / VEHICLE_INACTIVE / VEHICLE_NOT_CATEGORIZED /
// VEHICLE_CATEGORY_NOT_OFFERED / NO_PRIMARY_VEHICLE (or the existing
// PROFILE_PHOTO_REQUIRED). The phone shows the message verbatim in a dialog,
// with "View vehicle" / "Add vehicle" where the app can fix it; the car shows
// one short line. The driver stays offline. Older servers (plain-string
// detail, HOS rest) keep working.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';
import 'package:riden_driver_app/services/car_bridge.dart';
import 'package:riden_driver_app/services/hos_api.dart';
import 'package:riden_driver_app/widgets/go_online_blocked_dialog.dart';

import 'support/device_harness.dart';

const _online = 'POST /driver-rides/presence/online';

String _gate(String code, String message) =>
    '{"detail":{"code":"$code","message":"$message"}}';

const _messages = <String, String>{
  'NO_PRIMARY_VEHICLE':
      'Add a vehicle and make it your primary vehicle before going online.',
  'VEHICLE_NOT_APPROVED':
      "Your vehicle hasn't been approved yet. You can go online once Riden approves it.",
  'VEHICLE_INACTIVE':
      'Make this vehicle your active vehicle before going online.',
  'VEHICLE_NOT_CATEGORIZED':
      "Riden hasn't confirmed your vehicle class yet. We'll notify you when it's done.",
  'VEHICLE_CATEGORY_NOT_OFFERED':
      "Your vehicle class isn't offered in your city yet. Contact support.",
  'PROFILE_PHOTO_REQUIRED': 'Add a profile photo before going online.',
  'DOCUMENT_EXPIRED':
      'A required document has expired. Upload a renewed copy in Documents — you can go online again once it is approved.',
};

void main() {
  group('GoOnlineRefusal.forbidden', () {
    test('every gate code: the server message verbatim, and the right fix', () {
      const fixes = <String, GoOnlineFix>{
        'NO_PRIMARY_VEHICLE': GoOnlineFix.addVehicle,
        'VEHICLE_NOT_APPROVED': GoOnlineFix.viewVehicle,
        // Item 9 (journey audit N5): the vehicle list, where a vehicle is
        // made active.
        'VEHICLE_INACTIVE': GoOnlineFix.viewVehicle,
        'VEHICLE_NOT_CATEGORIZED': GoOnlineFix.viewVehicle,
        'VEHICLE_CATEGORY_NOT_OFFERED': GoOnlineFix.none,
        'PROFILE_PHOTO_REQUIRED': GoOnlineFix.editProfilePhoto,
        'DOCUMENT_EXPIRED': GoOnlineFix.openDocuments,
      };
      for (final e in _messages.entries) {
        final r = GoOnlineRefusal.forbidden(
          _gate(e.key, e.value.replaceAll('"', r'\"')),
        );
        expect(r.code, e.key);
        expect(r.message, e.value, reason: e.key);
        expect(r.isGate, isTrue, reason: e.key);
        expect(r.fix, fixes[e.key], reason: e.key);
        expect(r.carNotice, startsWith("Can't go online"), reason: e.key);
        expect(r.carNotice.length, lessThan(50), reason: e.key);
      }
      expect(
        GoOnlineRefusal.forbidden(_gate('VEHICLE_NOT_APPROVED', '')).fixLabel,
        'View vehicle',
      );
      expect(
        GoOnlineRefusal.forbidden(_gate('NO_PRIMARY_VEHICLE', '')).fixLabel,
        'Add vehicle',
      );
      expect(
        GoOnlineRefusal.forbidden(_gate('VEHICLE_INACTIVE', '')).fixLabel,
        'View vehicle',
      );
      expect(
        GoOnlineRefusal.forbidden(_gate('PROFILE_PHOTO_REQUIRED', '')).fixLabel,
        'Add profile photo',
      );
      final expired = GoOnlineRefusal.forbidden(_gate('DOCUMENT_EXPIRED', ''));
      expect(expired.fixLabel, 'Open Documents');
      expect(expired.message, contains('expired'));
      // The cached "approved" flag is dropped, as for DRIVER_NOT_ACTIVATED.
      expect(expired.isActivationRefusal, isTrue);
    });

    test('a gate code without a message still says something useful', () {
      final r = GoOnlineRefusal.forbidden(_gate('VEHICLE_NOT_APPROVED', ''));
      expect(r.message, 'Your vehicle is waiting for approval.');
    });

    test('HOS rest keeps its "you can go online at" line, as before', () {
      final r = GoOnlineRefusal.forbidden(
        '{"detail":{"code":"HOS_REST_REQUIRED","message":"You need 8 hours of rest.","can_go_online_at":"2026-10-09T20:00:00Z"}}',
        formatTime: (at) => at == null ? null : '13:00',
      );
      expect(
        r.message,
        'You need 8 hours of rest. You can go online at 13:00.',
      );
      expect(r.isGate, isFalse); // snackbar, not the vehicle dialog
      expect(r.fix, GoOnlineFix.none);
    });

    test('older servers: plain-string detail, unknown code, junk', () {
      final plain = GoOnlineRefusal.forbidden('{"detail":"Account suspended"}');
      expect(plain.message, 'Account suspended');
      expect(plain.code, isNull);
      expect(plain.isGate, isFalse);
      final other = GoOnlineRefusal.forbidden(
        _gate('SOMETHING_NEW', 'Not today.'),
      );
      expect(other.message, 'Not today.');
      expect(other.isGate, isFalse);
      expect(other.carNotice, 'Not today.');
      expect(
        GoOnlineRefusal.forbidden('<html>403</html>').message,
        GoOnlineRefusal.generic,
      );
    });
  });

  group('HosApi.goOnline against a scripted server', () {
    installFakeSecureStorage();
    Get.testMode = true;
    late Wire wire;

    setUp(() {
      resetDeviceState();
      Get.reset();
      wire = Wire();
    });
    tearDown(Get.reset);

    Future<GoOnlineRefusal?> goOnline(
      FutureOr<http.Response> Function(http.Request) respond,
    ) => withServer(wire, respond, () async {
      Get.put(AuthController()).token.value = 'tok';
      return HosApi.goOnline(49.28, -123.12);
    });

    test(
      '403 VEHICLE_NOT_APPROVED: refused with the code and the message',
      () async {
        final r = await goOnline(
          (req) => json({
            'detail': {
              'code': 'VEHICLE_NOT_APPROVED',
              'message': _messages['VEHICLE_NOT_APPROVED'],
            },
          }, 403),
        );
        expect(r, isNotNull);
        expect(r!.code, 'VEHICLE_NOT_APPROVED');
        expect(r.message, _messages['VEHICLE_NOT_APPROVED']);
        expect(r.fix, GoOnlineFix.viewVehicle);
        final sent = wire.to(_online).single;
        expect(sent.headers['Authorization'], 'Bearer tok');
        expect(wire.bodyOf(sent), {'lat': 49.28, 'lng': -123.12});
      },
    );

    test('403 NO_PRIMARY_VEHICLE: Add vehicle', () async {
      final r = await goOnline(
        (req) => json({
          'detail': {
            'code': 'NO_PRIMARY_VEHICLE',
            'message': _messages['NO_PRIMARY_VEHICLE'],
          },
        }, 403),
      );
      expect(r!.fix, GoOnlineFix.addVehicle);
      expect(r.message, _messages['NO_PRIMARY_VEHICLE']);
    });

    test(
      '2xx (current prod with an approved car): online, no refusal',
      () async {
        final r = await goOnline((req) => json({'is_online': true}));
        expect(r, isNull);
        expect(wire.to(_online), hasLength(1));
      },
    );

    test(
      'a non-JSON 403 is still a refusal, not "can\'t reach the server"',
      () async {
        final r = await goOnline((req) => http.Response('Forbidden', 403));
        expect(r!.message, GoOnlineRefusal.generic);
      },
    );

    test('startDuty (resume path) still returns just the message', () async {
      final msg = await withServer(
        wire,
        (req) => json({
          'detail': {
            'code': 'VEHICLE_INACTIVE',
            'message': _messages['VEHICLE_INACTIVE'],
          },
        }, 403),
        () async {
          Get.put(AuthController()).token.value = 'tok';
          return HosApi.startDuty(49.28, -123.12);
        },
      );
      expect(msg, _messages['VEHICLE_INACTIVE']);
    });

    test(
      'CarPlay: the duty step gives one short line, null when online',
      () async {
        final notice = await withServer(
          wire,
          (req) => json({
            'detail': {
              'code': 'VEHICLE_NOT_CATEGORIZED',
              'message': _messages['VEHICLE_NOT_CATEGORIZED'],
            },
          }, 403),
          () async {
            Get.put(AuthController()).token.value = 'tok';
            return CarBridgeService.openDuty(49.28, -123.12);
          },
        );
        expect(notice, "Can't go online: vehicle class not confirmed");

        Get.reset();
        final ok = await withServer(
          wire,
          (req) => json({'is_online': true}),
          () async {
            Get.put(AuthController()).token.value = 'tok';
            return CarBridgeService.openDuty(49.28, -123.12);
          },
        );
        expect(ok, isNull);
      },
    );
  });

  group('CarBridgeService.carState notice', () {
    test('shown while offline, blank once online', () {
      final offline = CarBridgeService.carState(
        online: false,
        booking: null,
        status: '',
        notice: "Can't go online: vehicle not approved yet",
      );
      expect(offline['online'], isFalse);
      expect(offline['notice'], "Can't go online: vehicle not approved yet");
      final online = CarBridgeService.carState(
        online: true,
        booking: null,
        status: '',
        notice: "Can't go online: vehicle not approved yet",
      );
      expect(online['notice'], '');
    });

    test('the rest of the contract is unchanged', () {
      final b = BookingModel.fromJson({
        'id': '66f0c0ffee0000000000abcd',
        'status': 'driver_assigned',
        'currency': 'CAD',
        'pickup_address': '1 Main St',
        'dropoff_address': '2 Side St',
      });
      final s = CarBridgeService.carState(
        online: true,
        booking: b,
        status: 'driver_assigned',
      );
      expect(s['hasActive'], isTrue);
      expect(s['hasRequest'], isFalse);
      expect(s['nextAction'], 'Arrived at pickup');
      expect(s['status'], 'driver_assigned');
    });
  });

  group('showGoOnlineBlockedDialog', () {
    Future<GoOnlineFix?> open(
      WidgetTester tester,
      GoOnlineRefusal r, {
      String? tap,
    }) async {
      GoOnlineFix? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  chosen = await showGoOnlineBlockedDialog(context, r),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('go-online-blocked')), findsOneWidget);
      expect(find.text(r.message), findsOneWidget); // verbatim
      if (tap != null) {
        await tester.tap(find.text(tap));
        await tester.pumpAndSettle();
      }
      return chosen;
    }

    testWidgets('not approved: View vehicle opens the vehicle screen', (
      tester,
    ) async {
      final r = GoOnlineRefusal(
        _messages['VEHICLE_NOT_APPROVED']!,
        code: 'VEHICLE_NOT_APPROVED',
      );
      expect(
        await open(tester, r, tap: 'View vehicle'),
        GoOnlineFix.viewVehicle,
      );
    });

    testWidgets('not categorized: View vehicle too', (tester) async {
      final r = GoOnlineRefusal(
        _messages['VEHICLE_NOT_CATEGORIZED']!,
        code: 'VEHICLE_NOT_CATEGORIZED',
      );
      expect(
        await open(tester, r, tap: 'View vehicle'),
        GoOnlineFix.viewVehicle,
      );
    });

    testWidgets('no primary vehicle: Add vehicle', (tester) async {
      final r = GoOnlineRefusal(
        _messages['NO_PRIMARY_VEHICLE']!,
        code: 'NO_PRIMARY_VEHICLE',
      );
      expect(await open(tester, r, tap: 'Add vehicle'), GoOnlineFix.addVehicle);
    });

    testWidgets('"Not now" leaves the driver where they are', (tester) async {
      final r = GoOnlineRefusal(
        _messages['NO_PRIMARY_VEHICLE']!,
        code: 'NO_PRIMARY_VEHICLE',
      );
      expect(await open(tester, r, tap: 'Not now'), GoOnlineFix.none);
    });

    testWidgets('class not offered: message and OK only', (tester) async {
      final r = GoOnlineRefusal(
        _messages['VEHICLE_CATEGORY_NOT_OFFERED']!,
        code: 'VEHICLE_CATEGORY_NOT_OFFERED',
      );
      await open(tester, r);
      expect(find.byKey(const Key('go-online-blocked-fix')), findsNothing);
      expect(find.text('Not now'), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('go-online-blocked')), findsNothing);
    });
  });
}
