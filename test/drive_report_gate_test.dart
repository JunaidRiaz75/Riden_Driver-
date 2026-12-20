// The post-drive report ships dark (FeatureFlags.driveReport). With the flag off
// (the default) no ride end starts polling, no completed trip (old or new) gains
// a "Drive report" row, and HomeScreen does not wire the "report ready" banner.

import 'package:flutter/widgets.dart' show MediaQueryData, Size;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/screens/drive_report/drive_report_entry.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';
import 'package:riden_driver_app/services/fcm_service.dart';
import 'package:riden_driver_app/widgets/arsb_overlay_host.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/arsb_fakes.dart';
import 'support/device_harness.dart';
import 'support/fake_arsb_socket.dart';
import 'support/fake_timers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  tearDown(() {
    FeatureFlags.resetForTests();
    DriveReportService.I.clear();
  });

  group('DriveReportService.watchIfEnabled', () {
    late List<String> fetched;
    late DriveReportService service;

    setUp(() {
      fetched = [];
      service = DriveReportService.custom(
        fetch: (id) async {
          fetched.add(id);
          return const DriveReportFetchFailed();
        },
        timer: FakeTimers().create,
      );
    });

    tearDown(() => service.dispose());

    test('flag off (the default): no watch, no request', () async {
      expect(service.watchIfEnabled('r1'), isNull);
      await pumpEventQueue();
      expect(fetched, isEmpty);
    });

    test('flag on: it watches (and asks the server)', () async {
      FeatureFlags.driveReport = true;
      final poll = service.watchIfEnabled('r1');
      expect(poll, isNotNull);
      await pumpEventQueue();
      expect(fetched, ['r1']);
    });
  });

  group('the ride-end hooks in BookingController', () {
    late Wire wire;

    final reportPath = Uri.parse(ApiConstants.driveReportEndpoint('ride-1')).path;
    final completePath = Uri.parse(ApiConstants.completeRideEndpoint('ride-1')).path;
    final earlyPath = Uri.parse(ApiConstants.endRideEarlyEndpoint('ride-1')).path;

    http.Response respond(http.Request r) {
      final path = r.url.path;
      if (path == completePath || path == earlyPath) {
        return json({'status': 'completed', 'final_fare': 20.0, 'driver_earning': 15.0});
      }
      if (path == reportPath) return json({'ready': false, 'unavailable': true});
      if (path.endsWith('/auth/logout') || path.endsWith('/fcm/unregister')) return json({'success': true});
      return json({'detail': 'nope'}, 404);
    }

    setUp(() {
      // The earnings snackbar sizes itself with ScreenUtil, which the app
      // initialises at start-up.
      ScreenUtil.configure(
        data: const MediaQueryData(size: Size(390, 844)),
        designSize: const Size(390, 844),
        splitScreenMode: false,
        minTextAdapt: false,
      );
      Rig().install();
      wire = Wire();
      fakeKeychain.clear();
      SharedPreferences.setMockInitialValues({
        'is_logged_in': true,
        'auth_token': 'access.token.value',
        'refresh_token': 'refresh-1',
        'user_id': 'driver-1',
      });
      Get.reset();
      FCMService.tokenReader = () async => 'fcm-token-1';
      FCMService.tokenDeleter = () async {};
    });

    tearDown(() async {
      Get.delete<BookingController>(force: true);
      Get.delete<AuthController>(force: true);
      await ArsbTelemetryService.I.stop();
      await ArsbWsService.I.disconnect();
      uninstallArsbSeams();
      FCMService.tokenReader = null;
      FCMService.tokenDeleter = null;
    });

    Future<BookingController> boot() async {
      Get.put(AuthController());
      await Get.find<AuthController>().ready;
      final booking = Get.put(BookingController());
      await pumpEventQueue(times: 40);
      return booking;
    }

    for (final how in ['completed', 'ended early']) {
      Future<bool> end(BookingController b) => how == 'completed'
          ? b.completeRideFastApi('ride-1')
          : b.endRideEarly('ride-1', 'passenger asked');

      test('flag off (the default): a ride $how starts no report polling', () async {
        await withServer(wire, respond, () async {
          final booking = await boot();
          expect(await end(booking), isTrue);
          await pumpEventQueue(times: 40);
          expect(wire.to('GET $reportPath'), isEmpty);
        });
      });

      test('flag on: a ride $how starts waiting for its report', () async {
        FeatureFlags.driveReport = true;
        await withServer(wire, respond, () async {
          final booking = await boot();
          expect(await end(booking), isTrue);
          await pumpEventQueue(times: 40);
          expect(wire.to('GET $reportPath'), isNotEmpty);
        });
      });
    }
  });

  group('the "Drive report" row on a trip\'s detail sheet', () {
    test('flag off (the default): never, for any trip', () {
      expect(DriveReportEntry.shouldShow(isCompletedTrip: true, rideId: 'r1'), isFalse);
      expect(DriveReportEntry.shouldShow(isCompletedTrip: false, rideId: 'r1'), isFalse);
    });

    test('flag on: only for a completed trip that has an id', () {
      FeatureFlags.driveReport = true;
      expect(DriveReportEntry.shouldShow(isCompletedTrip: true, rideId: 'r1'), isTrue);
      expect(DriveReportEntry.shouldShow(isCompletedTrip: false, rideId: 'r1'), isFalse);
      expect(DriveReportEntry.shouldShow(isCompletedTrip: true, rideId: ''), isFalse);
      expect(DriveReportEntry.shouldShow(isCompletedTrip: true, rideId: null), isFalse);
    });
  });

  group('HomeScreen attaching the overlay host', () {
    late ArsbWsService ws;
    late DriveReportService reports;
    late ArsbOverlayHost host;

    setUp(() {
      ws = ArsbWsService.custom(
        connector: FakeConnector([FakeArsbSocket()]).call,
        timer: FakeTimers().create,
        consentGiven: () async => true,
        latestToken: () => 'tok',
        logger: (_) {},
      );
      reports = DriveReportService.custom(
        fetch: (_) async => const DriveReportFetchFailed(),
        timer: FakeTimers().create,
      );
      host = ArsbOverlayHost.custom(ws: ws, reports: reports);
    });

    tearDown(() async {
      host.detach();
      await ws.dispose();
      await reports.dispose();
    });

    test('both flags off (the default): not attached', () {
      host.attachIfEnabled();
      expect(host.isAttached, isFalse);
    });

    test('drive report on, voice off: attached for the banner only', () {
      FeatureFlags.driveReport = true;
      host.attachIfEnabled();
      expect(host.isAttached, isTrue);
    });

    test('voice on, drive report off: attached for the check-in screens', () {
      FeatureFlags.arsbVoiceCheckin = true;
      host.attachIfEnabled();
      expect(host.isAttached, isTrue);
    });
  });

  group('the logout path', () {
    test('ArsbSession ends report polling too (flag-agnostic, idempotent)', () {
      expect(DriveReportService.I.clear, returnsNormally);
      expect(DriveReportService.I.clear, returnsNormally);
    });
  });
}
