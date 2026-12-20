// Start Ride with the pickup-PIN contract, through the real BookingController
// and a scripted server:
// - pickup_pin_required == true: the PIN is asked first and sent in the JSON
//   body, never the URL (no 403 round trip); a Start is never saved for
//   later, offline or when the network dies mid-tap; 429 PIN_LOCKED shows the
//   server's "ask for a New PIN" message;
// - pickup_pin_required == false: Start is saved offline as before, whatever
//   the "server once asked" heuristic says;
// - field absent (older API): the heuristic decides, and the 403 -> ask PIN
//   fallback still works.

import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/widgets/pickup_pin_dialog.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/services/offline_action_queue.dart';
import 'package:riden_driver_app/services/offline_layer.dart';
import 'package:riden_driver_app/utils/api_error.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/arsb_fakes.dart';
import '../support/device_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late Wire wire;
  late Map<String, dynamic> live;
  late Map<String, http.Response Function(http.Request)> routes;
  late bool serverDown;
  late int prompts;
  late String? typedPin;
  late List<String?> notices;

  Map<String, dynamic> ride({Object? pinRequired = _absent}) => {
    'id': 'ride-1',
    'status': 'driver_arrived',
    'pickup_lat': 49.27,
    'pickup_lng': -123.10,
    'dropoff_lat': 49.30,
    'dropoff_lng': -123.14,
    'pickup_address': '1 Pickup Rd, Vancouver',
    'dropoff_address': '9 Drop St, Vancouver',
    'estimated_fare': 24.5,
    'currency': 'CAD',
    if (!identical(pinRequired, _absent)) 'pickup_pin_required': pinRequired,
  };

  FutureOr<http.Response> respond(http.Request r) {
    if (serverDown && r.url.path.endsWith('/start')) {
      throw http.ClientException('no route to host');
    }
    final custom = routes['${r.method} ${r.url.path}'];
    if (custom != null) return custom(r);
    if (r.url.path.endsWith('/driver-rides/ride-1/live')) {
      return json({'ride': live});
    }
    if (r.url.path.endsWith('/driver-rides/activities')) {
      return json({
        'items': r.url.queryParameters['filter'] == 'active'
            ? [live]
            : <Object>[],
      });
    }
    if (r.url.path.endsWith('/driver-rides/available')) return json(<Object>[]);
    return json({'detail': 'Not Found'}, 404);
  }

  List<http.Request> starts() => wire.to('POST /driver-rides/ride-1/start');

  setUp(() async {
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
    Rig().install();
    wire = Wire();
    live = ride();
    routes = {};
    serverDown = false;
    prompts = 0;
    typedPin = '4821';
    notices = [];
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'auth_token': 'access.token.value',
      'refresh_token': 'refresh-1',
      'user_id': 'driver-1',
    });
    Get.reset();
    OfflineLayer.resetForTests();
    OfflineActionQueue.I.clear();
    BookingController.pickupPinSeen = false;
    FeatureFlags.offlineActionQueue = true;
  });

  tearDown(() async {
    FeatureFlags.resetForTests();
    BookingController.pickupPinSeen = false;
    Get.delete<BookingController>(force: true);
    Get.delete<AuthController>(force: true);
    await ArsbTelemetryService.I.stop();
    uninstallArsbSeams();
    OfflineActionQueue.I.clear();
    await ConnectionMonitor.I.onTransport([ConnectivityResult.wifi]);
  });

  Future<BookingController> boot() async {
    Get.put(AuthController());
    await Get.find<AuthController>().ready;
    final booking = Get.put(BookingController());
    await pumpEventQueue(times: 40);
    await booking.fetchActiveBooking();
    await pumpEventQueue(times: 20);
    booking.pickupPinPrompt = ({String? notice}) async {
      notices.add(notice);
      prompts++;
      return typedPin;
    };
    return booking;
  }

  Future<void> offline() =>
      ConnectionMonitor.I.onTransport([ConnectivityResult.none]);

  group('pickup_pin_required == true', () {
    setUp(() => live = ride(pinRequired: true));

    test(
      'the PIN is asked first and sent in the body (one request, no 403 trip)',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          expect(b.currentBooking?.pickupPinRequired, isTrue);
          routes['POST /driver-rides/ride-1/start'] = (_) => json({'ok': 1});
          expect(await b.startRide('ride-1'), isTrue);
          expect(prompts, 1);
          expect(starts(), hasLength(1));
          expect(_pinOf(starts().single), '4821');
          expect(starts().single.url.queryParameters, isEmpty);
        });
      },
    );

    test('cancelling the PIN prompt sends nothing', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        typedPin = null;
        expect(await b.startRide('ride-1'), isFalse);
        typedPin = '';
        expect(await b.startRide('ride-1'), isFalse);
        expect(prompts, 2);
        expect(starts(), isEmpty);
        expect(OfflineActionQueue.I.isEmpty, isTrue);
      });
    });

    test('a wrong PIN (403) is a failure, not saved for later', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/start'] = (_) =>
            json({'detail': 'Wrong pickup PIN'}, 403);
        expect(await b.startRide('ride-1'), isFalse);
        expect(starts(), hasLength(1));
        expect(OfflineActionQueue.I.isEmpty, isTrue);
      });
    });

    test('429 PIN_LOCKED: the server message, no retry, not queued', () async {
      final shown = <String>[];
      RidenSnackbar.debugSink = (kind, title, message) =>
          shown.add('$kind|$message');
      addTearDown(() => RidenSnackbar.debugSink = null);
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/start'] = (_) => json({
          'detail': {
            'code': 'PIN_LOCKED',
            'message': 'Too many wrong PINs. Ask the rider for a New PIN.',
          },
        }, 429);
        expect(await b.startRide('ride-1'), isFalse);
        expect(prompts, 1, reason: 'the dialog does not reopen');
        expect(starts(), hasLength(1));
        expect(OfflineActionQueue.I.isEmpty, isTrue);
        expect(
          shown.where((s) => s.contains('Ask the rider for a New PIN.')),
          hasLength(1),
        );
      });
    });

    test('429 PIN_ATTEMPTS (what the API sends): the server message, no retry, not queued', () async {
      final shown = <String>[];
      RidenSnackbar.debugSink = (kind, title, message) =>
          shown.add('$kind|$message');
      addTearDown(() => RidenSnackbar.debugSink = null);
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/start'] = (_) => json({
          'detail': {
            'code': 'PIN_ATTEMPTS',
            'message': 'Too many wrong PINs. Ask the rider for a New PIN.',
          },
        }, 429);
        expect(await b.startRide('ride-1'), isFalse);
        expect(prompts, 1, reason: 'the dialog does not reopen');
        expect(starts(), hasLength(1));
        expect(OfflineActionQueue.I.isEmpty, isTrue);
        expect(
          shown.where((s) => s.contains('Ask the rider for a New PIN.')),
          hasLength(1),
        );
      });
    });

    test('429 PIN_LOCKED with no message: the New PIN fallback text', () async {
      final shown = <String>[];
      RidenSnackbar.debugSink = (kind, title, message) => shown.add(message);
      addTearDown(() => RidenSnackbar.debugSink = null);
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/start'] = (_) => json({
          'detail': {'code': 'PIN_LOCKED'},
        }, 429);
        expect(await b.startRide('ride-1'), isFalse);
        expect(shown, contains(pinLockedMessage));
      });
    });

    test('offline: never queued, never asks, nothing sent', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        await offline();
        expect(OfflineLayer.shouldSaveTaps, isTrue);
        expect(await b.startRide('ride-1'), isFalse);
        expect(prompts, 0);
        expect(starts(), isEmpty);
        expect(OfflineActionQueue.I.isEmpty, isTrue);
      });
    });

    test('the network dies after the PIN is typed: still not queued', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        serverDown = true;
        expect(await b.startRide('ride-1'), isFalse);
        expect(prompts, 1);
        expect(OfflineActionQueue.I.isEmpty, isTrue);
      });
    });
  });

  group('pickup_pin_required == false', () {
    setUp(() => live = ride(pinRequired: false));

    test(
      'offline: Start is queued, even if the server once asked for a PIN',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          BookingController.pickupPinSeen = true; // stale heuristic
          await offline();
          expect(await b.startRide('ride-1'), isTrue);
          expect(prompts, 0);
          expect(OfflineActionQueue.I.actions.single.kind, QueuedKind.start);
          expect(starts(), isEmpty);
        });
      },
    );

    test('online: a plain Start with no PIN and no prompt', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/start'] = (_) => json({'ok': 1});
        expect(await b.startRide('ride-1'), isTrue);
        expect(prompts, 0);
        expect(starts().single.url.queryParameters, isEmpty);
      });
    });

    test(
      'the network dies mid-tap: queued (the heuristic is ignored)',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          BookingController.pickupPinSeen = true;
          serverDown = true;
          expect(await b.startRide('ride-1'), isTrue);
          expect(OfflineActionQueue.I.actions.single.kind, QueuedKind.start);
        });
      },
    );
  });

  group('PIN missing on the ride (PIN_MISSING_REGENERATE)', () {
    const missing = {
      'detail': {
        'code': 'PIN_MISSING_REGENERATE',
        'message': 'Pickup PIN missing for this ride - ask the rider.',
      },
    };

    test(
      'the dialog reopens with the message, then the new code starts it',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          live = ride(pinRequired: true);
          await b.fetchActiveBooking();
          final typed = <String>['1111', '2222'];
          b.pickupPinPrompt = ({String? notice}) async {
            notices.add(notice);
            return typed.removeAt(0);
          };
          routes['POST /driver-rides/ride-1/start'] = (r) =>
              _pinOf(r) == '2222' ? json({'ok': 1}) : json(missing, 403);
          expect(await b.startRide('ride-1'), isTrue);
          expect(notices, [null, PickupPinDialog.missingNotice]);
          expect(starts(), hasLength(2));
          expect(_pinOf(starts().last), '2222');
          expect(starts().last.url.queryParameters, isEmpty);
        });
      },
    );

    test(
      'cancelling the reopened dialog ends the Start, nothing queued',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          live = ride(pinRequired: true);
          await b.fetchActiveBooking();
          var n = 0;
          b.pickupPinPrompt = ({String? notice}) async {
            notices.add(notice);
            return n++ == 0 ? '1111' : null;
          };
          routes['POST /driver-rides/ride-1/start'] = (_) => json(missing, 403);
          expect(await b.startRide('ride-1'), isFalse);
          expect(notices, [null, PickupPinDialog.missingNotice]);
          expect(starts(), hasLength(1));
          expect(OfflineActionQueue.I.isEmpty, isTrue);
        });
      },
    );

    test(
      'field absent: the first 403 opens the dialog with the message',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          routes['POST /driver-rides/ride-1/start'] = (r) =>
              _pinOf(r) == '4821' ? json({'ok': 1}) : json(missing, 403);
          expect(await b.startRide('ride-1'), isTrue);
          expect(notices, [PickupPinDialog.missingNotice]);
        });
      },
    );

    test(
      'a wrong PIN keeps today behaviour: failure, no reopened dialog',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          live = ride(pinRequired: true);
          await b.fetchActiveBooking();
          routes['POST /driver-rides/ride-1/start'] = (_) =>
              json({'detail': 'Wrong pickup PIN'}, 403);
          expect(await b.startRide('ride-1'), isFalse);
          expect(notices, [null]);
          expect(starts(), hasLength(1));
        });
      },
    );

    test('offline: still never queued or asked', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        live = ride(pinRequired: true);
        await b.fetchActiveBooking();
        await offline();
        expect(await b.startRide('ride-1'), isFalse);
        expect(notices, isEmpty);
        expect(OfflineActionQueue.I.isEmpty, isTrue);
      });
    });
  });

  group('PIN required far from pickup (PIN_REQUIRED_FAR_FROM_PICKUP)', () {
    const far = {
      'detail': {
        'code': 'PIN_REQUIRED_FAR_FROM_PICKUP',
        'message':
            "You're more than 200 m from the pickup. Ask the rider for the "
            'code (PIN) in their app, then try again.',
      },
    };
    final farMessage = (far['detail'] as Map)['message'];

    test(
      'field absent: the PIN dialog opens with the server message',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          routes['POST /driver-rides/ride-1/start'] = (r) =>
              _pinOf(r) == '4821' ? json({'ok': 1}) : json(far, 403);
          expect(await b.startRide('ride-1'), isTrue);
          expect(notices, [farMessage]);
          expect(_pinOf(starts().last), '4821');
          expect(starts().last.url.queryParameters, isEmpty);
        });
      },
    );

    test('the code alone (message without "PIN") still opens it', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        routes['POST /driver-rides/ride-1/start'] = (r) => _pinOf(r) == '4821'
            ? json({'ok': 1})
            : json({
                'detail': {
                  'code': 'PIN_REQUIRED_FAR_FROM_PICKUP',
                  'message': 'Too far from the pickup.',
                },
              }, 403);
        expect(await b.startRide('ride-1'), isTrue);
        expect(notices, ['Too far from the pickup.']);
      });
    });

    test('refused again after a typed PIN: dialog reopens with it', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        live = ride(pinRequired: true);
        await b.fetchActiveBooking();
        final typed = <String>['1111', '2222'];
        b.pickupPinPrompt = ({String? notice}) async {
          notices.add(notice);
          return typed.removeAt(0);
        };
        routes['POST /driver-rides/ride-1/start'] = (r) =>
            _pinOf(r) == '2222' ? json({'ok': 1}) : json(far, 403);
        expect(await b.startRide('ride-1'), isTrue);
        expect(notices, [null, farMessage]);
      });
    });
  });

  group('ride_updated frame', () {
    Map<String, dynamic> frame({bool changed = true, String id = 'ride-1'}) => {
      'event': 'ride_updated',
      'ride_id': id,
      'status': 'driver_arrived',
      'pickup_pin_required': true,
      'pickup_pin_reason': 'passenger',
      if (changed) 'pickup_pin_changed': true,
    };

    List<http.Request> lives() => wire.to('GET /driver-rides/ride-1/live');

    test(
      'pickup_pin_changed: banner, dialog digits cleared, ride re-read',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          final banners = <String>[];
          b.newPinBanner = (t, m) => banners.add('$t|$m');
          final before = lives().length;
          final resets = b.pinDialogReset.value;
          DriverSocketService.I.handleFrameForTest(frame());
          await pumpEventQueue(times: 20);
          expect(banners, [
            'Rider made a new PIN|Their old code no longer works. '
                'Ask them for the new one.',
          ]);
          expect(b.pinDialogReset.value, resets + 1);
          expect(lives().length, before + 1);
        });
      },
    );

    test('another update on the active ride: re-read, no banner', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        final banners = <String>[];
        b.newPinBanner = (t, m) => banners.add(t);
        final before = lives().length;
        DriverSocketService.I.handleFrameForTest(frame(changed: false));
        await pumpEventQueue(times: 20);
        expect(banners, isEmpty);
        expect(b.pinDialogReset.value, 0);
        expect(lives().length, before + 1);
      });
    });

    test('a ride that is not on screen is ignored', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        final banners = <String>[];
        b.newPinBanner = (t, m) => banners.add(t);
        final before = wire.requests.length;
        DriverSocketService.I.handleFrameForTest(frame(id: 'ride-9'));
        await pumpEventQueue(times: 20);
        expect(banners, isEmpty);
        expect(b.pinDialogReset.value, 0);
        expect(wire.requests.length, before);
      });
    });
  });

  group('field absent (older API)', () {
    test('heuristic off: offline Start is queued', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        expect(b.currentBooking?.pickupPinRequired, isNull);
        await offline();
        expect(await b.startRide('ride-1'), isTrue);
        expect(OfflineActionQueue.I.actions.single.kind, QueuedKind.start);
      });
    });

    test('heuristic on: offline Start is not queued', () async {
      await withServer(wire, respond, () async {
        final b = await boot();
        BookingController.pickupPinSeen = true;
        await offline();
        expect(await b.startRide('ride-1'), isFalse);
        expect(OfflineActionQueue.I.isEmpty, isTrue);
        expect(starts(), isEmpty);
      });
    });

    test(
      'a 403 PIN refusal still asks the PIN and retries with it in the body',
      () async {
        await withServer(wire, respond, () async {
          final b = await boot();
          routes['POST /driver-rides/ride-1/start'] = (r) => _pinOf(r) == '4821'
              ? json({'ok': 1})
              : json({'detail': 'Pickup PIN required'}, 403);
          expect(await b.startRide('ride-1'), isTrue);
          expect(prompts, 1);
          expect(starts(), hasLength(2));
          expect(_pinOf(starts().last), '4821');
          expect(starts().last.url.queryParameters, isEmpty);
          expect(BookingController.pickupPinSeen, isTrue);
        });
      },
    );
  });
}

const Object _absent = Object();

/// The `pin` a Start request sent in its JSON body, or null.
String? _pinOf(http.Request r) {
  if (r.body.isEmpty) return null;
  final decoded = jsonDecode(r.body);
  return decoded is Map ? decoded['pin']?.toString() : null;
}
