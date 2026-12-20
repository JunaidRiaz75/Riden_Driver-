// Voice check-ins ship dark (FeatureFlags.arsbVoiceCheckin).
//
// Without the gate the consent sheet appeared to EVERY undecided driver about
// four seconds after Home, even against an API that answers
// GET /drivers/me/voice-consent with 404 (that maps to "never asked"), and
// "No thanks" silently re-prompted each session. With the flag off (the
// default) nothing of the voice feature is reachable: no timer, no request, no
// sheet, no microphone prompt, no Settings row, no push handling.

import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/Menu/Settings/settings_sheet.dart';
import 'package:riden_driver_app/Menu/Settings/voice_checkin_setting_row.dart';
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/theme/theme_controller.dart';
import 'package:riden_driver_app/widgets/voice_consent_sheet.dart';

import 'support/device_harness.dart';

/// The real ThemeController starts a once-a-minute timer; a widget test must not
/// leave one pending.
class _QuietThemeController extends ThemeController {
  @override
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  tearDown(() {
    FeatureFlags.resetForTests();
    ArsbVoiceConsentService.I.clear();
    Get.reset();
  });

  group('Home offering the consent sheet (VoiceConsentSheet.offerAfterHome)', () {
    test('flag off (the default): returns at once and calls nothing', () async {
      var prompts = 0;
      var mics = 0;
      ArsbVoiceConsentService.I.current.value = const VoiceConsent(given: true, locale: 'en-CA');
      final started = DateTime.now();
      await VoiceConsentSheet.offerAfterHome(
        mounted: () => true,
        isBusy: () => false,
        delay: const Duration(seconds: 30),
        prompt: ({isBusy}) async => prompts++,
        askMic: ({isBusy}) async {
          mics++;
          return true;
        },
      );
      expect(prompts, 0);
      expect(mics, 0);
      expect(DateTime.now().difference(started), lessThan(const Duration(seconds: 5)),
          reason: 'does not even wait out the delay');
    });

    test('flag off against an API that 404s: not one request is made', () async {
      final wire = Wire();
      await withServer(wire, (r) => json({'detail': 'Not Found'}, 404), () async {
        await VoiceConsentSheet.offerAfterHome(
          mounted: () => true,
          isBusy: () => false,
          delay: Duration.zero,
        );
        await pumpEventQueue();
      });
      expect(wire.requests, isEmpty);
      expect(wire.stray, isEmpty);
    });

    test('flag on: prompts once after the delay, then settles the mic for a driver who opted in', () async {
      FeatureFlags.arsbVoiceCheckin = true;
      var prompts = 0;
      var mics = 0;
      await VoiceConsentSheet.offerAfterHome(
        mounted: () => true,
        isBusy: () => false,
        delay: Duration.zero,
        prompt: ({isBusy}) async {
          prompts++;
          ArsbVoiceConsentService.I.current.value = const VoiceConsent(given: true, locale: 'en-CA');
        },
        askMic: ({isBusy}) async {
          mics++;
          return true;
        },
      );
      expect(prompts, 1);
      expect(mics, 1);
    });

    test('flag on: no mic prompt for a driver who has not opted in', () async {
      FeatureFlags.arsbVoiceCheckin = true;
      var mics = 0;
      await VoiceConsentSheet.offerAfterHome(
        mounted: () => true,
        isBusy: () => false,
        delay: Duration.zero,
        prompt: ({isBusy}) async {},
        askMic: ({isBusy}) async {
          mics++;
          return true;
        },
      );
      expect(mics, 0);
    });

    test('flag on: nothing happens if Home is gone by the time the delay is up', () async {
      FeatureFlags.arsbVoiceCheckin = true;
      var prompts = 0;
      await VoiceConsentSheet.offerAfterHome(
        mounted: () => false,
        isBusy: () => false,
        delay: Duration.zero,
        prompt: ({isBusy}) async => prompts++,
      );
      expect(prompts, 0);
    });

    Future<void> pumpHome(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      // A driver the (404ing) API reports as never asked.
      ArsbVoiceConsentService.I.current.value = VoiceConsent.none;
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => GetMaterialApp(
          theme: ThemeData.dark(),
          home: const Scaffold(body: Center(child: Text('home'))),
        ),
      ));
      unawaited(VoiceConsentSheet.offerAfterHome(mounted: () => true, isBusy: () => false));
    }

    testWidgets('flag off: an undecided driver is never shown the sheet', (tester) async {
      await pumpHome(tester);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Voice safety check-ins'), findsNothing);
      expect(ArsbVoiceConsentService.I.promptedThisSession, isFalse);
    });

    testWidgets('flag on: the same undecided driver is offered the sheet after about 4 s', (tester) async {
      FeatureFlags.arsbVoiceCheckin = true;
      await pumpHome(tester);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Voice safety check-ins'), findsNothing, reason: 'not before the delay');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Voice safety check-ins'), findsOneWidget);
      Get.back();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    });
  });

  group('the check-in push (arsb_checkin)', () {
    const data = {'type': 'arsb_checkin', 'ride_id': 'r1', 'kind': 'check_in'};

    test('flag off (the default): not recognised, falls through as it did before', () {
      expect(NotificationRouter.handle(const RemoteMessage(data: data)), isFalse);
      expect(NotificationRouter.openFromData(data), isFalse);
    });

    test('flag on: handled by reopening the check-in channel, never as a ride', () {
      FeatureFlags.arsbVoiceCheckin = true;
      expect(NotificationRouter.handle(const RemoteMessage(data: data)), isTrue);
      expect(NotificationRouter.openFromData(data), isTrue);
    });

    test('the predicates themselves are flag-agnostic', () {
      expect(NotificationRouter.isArsbCheckin(data), isTrue);
      expect(NotificationRouter.isArsbCheckin({'event': 'arsb_checkin'}), isTrue);
      expect(NotificationRouter.isArsbCheckin({'type': 'ride', 'ride_id': 'r1'}), isFalse);
      expect(NotificationRouter.handleArsbCheckin(data), isTrue);
      expect(NotificationRouter.handleArsbCheckin({'type': 'ride'}), isFalse);
    });
  });

  group('the Settings row', () {
    Future<void> pumpSettings(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      ArsbVoiceConsentService.I.current.value = VoiceConsent.none;
      Get.put<ThemeController>(_QuietThemeController());
      void noop() {}
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => GetMaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: SettingsSheet(
              onHomePressed: noop,
              onMenuPressed: noop,
              onBackPressed: noop,
              onChangePasswordPressed: noop,
              onDocumentsPressed: noop,
              onLogoutPressed: noop,
              onDeleteAccountPressed: noop,
              onActionPressed: noop,
              currentActionText: 'Go online',
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('flag off (the default): no voice row in Settings', (tester) async {
      await pumpSettings(tester);
      expect(find.byType(VoiceCheckinSettingRow), findsNothing);
      expect(find.text('Voice safety check-ins'), findsNothing);
    });

    testWidgets('flag on: the row is there', (tester) async {
      FeatureFlags.arsbVoiceCheckin = true;
      await pumpSettings(tester);
      expect(find.byType(VoiceCheckinSettingRow), findsOneWidget);
      expect(find.text('Voice safety check-ins'), findsOneWidget);
    });
  });
}
