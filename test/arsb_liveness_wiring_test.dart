// The M-02 LIVENESS frame, end to end through the real ArsbWsService ->
// ArsbOverlayHost -> check-in sheet -> liveness feedback path (fake socket,
// fake microphone, fake voice): pass shows the verified tick, retry the amber
// sheet with the server's liveness_reason, fail the red sheet.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/liveness_flow_controller.dart';
import 'package:riden_driver_app/l10n/app_localizations.dart';
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/services/arsb_voice_player.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/theme/app_theme.dart';
import 'package:riden_driver_app/widgets/arsb_checkin_overlay.dart';
import 'package:riden_driver_app/widgets/arsb_overlay_host.dart';
import 'package:riden_driver_app/widgets/arsb_top_layer.dart';
import 'package:riden_driver_app/widgets/geofence_alert_banner.dart';

import 'support/arsb_test_app.dart';
import 'support/fake_arsb_socket.dart';
import 'support/fake_audio.dart';
import 'support/fake_timers.dart';

String frame(Map<String, dynamic> m) => jsonEncode(m);

Widget app(Widget home) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, child) => GetMaterialApp(
        theme: AppTheme.darkTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.dark,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );

void main() {
  arsbTestSetUp();

  // A button hidden under another widget must fail the test, not just warn.
  setUpAll(() => WidgetController.hitTestWarningShouldBeFatal = true);
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  setUp(() => GeofenceAlertBanner.silent = true);
  tearDown(() {
    ArsbVoiceConsentService.I.clear();
    Get.reset();
  });

  late FakeConnector connector;
  late FakeTimers timers;
  late FakeClock clock;
  late ArsbWsService ws;
  late ArsbOverlayHost host;
  late FakeRecorder recorder;
  late FakeAudioBackend backend;
  late FakeArsbSocket socket;
  late StreamController<bool> consentChanges;

  final title = find.text('Riden Safety Check — please respond');

  /// A ride with an open check-in whose spoken reply has gone up the socket.
  Future<void> boot(WidgetTester tester, {bool flag = true}) async {
    ArsbUiFlags.livenessFeedback = flag;
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    socket = FakeArsbSocket();
    connector = FakeConnector([socket]);
    clock = FakeClock();
    timers = FakeTimers(clock: clock);
    recorder = FakeRecorder();
    backend = FakeAudioBackend();
    consentChanges = StreamController<bool>.broadcast();
    ws = ArsbWsService.custom(
      connector: connector.call,
      timer: timers.create,
      consentGiven: () async => true,
      consentChanges: consentChanges.stream,
      latestToken: () => 'tok',
      refreshToken: () async => false,
      logger: (_) {},
      backoff: ArsbBackoff(jitter: 0),
    );
    host = ArsbOverlayHost.custom(
      ws: ws,
      recorderFactory: () => recorder,
      player: ArsbVoicePlayer(backend),
      now: clock.call,
    );
    await tester.pumpWidget(app(const Scaffold(body: Center(child: Text('map')))));
    host.attach();
    await ws.connectToRide('r1', 'jwt');
    await tester.pump();

    socket.push(frame({
      'type': 'CHECK_IN_REQUEST',
      'ride_id': 'r1',
      'text': 'Say maple',
      'challenge_word': 'maple',
      'respond_within_s': 30,
    }));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(title, findsOneWidget);
  }

  Future<void> speak(WidgetTester tester) async {
    final gesture = await tester.startGesture(tester.getCenter(find.byIcon(Icons.mic_rounded)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    clock.advance(const Duration(seconds: 2));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(socket.sent, hasLength(greaterThanOrEqualTo(1)), reason: 'the AUDIO frame went up');
  }

  Future<void> receive(WidgetTester tester, Map<String, dynamic> liveness) async {
    socket.push(frame({'type': 'LIVENESS', ...liveness}));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> cleanUp(WidgetTester tester) async {
    host.detach();
    await ws.dispose();
    unawaited(consentChanges.close());
  }

  /// Removes whatever a test left up before the "no pending timers" check.
  void livenessTest(String description, Future<void> Function(WidgetTester tester) body) {
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } finally {
        ArsbTopLayer.hideAll();
        ArsbCheckinOverlay.hide();
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
      }
    });
  }

  livenessTest('pass: the "Voice verified" tick shows over the sheet, then the check-in carries on', (tester) async {
    await boot(tester);
    await speak(tester);
    await receive(tester, {'liveness': 'pass', 'liveness_reason': null});

    expect(find.text('Voice verified'), findsOneWidget);
    expect(find.text('Try Again'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(find.text('Voice verified'), findsNothing, reason: 'it holds for 1.5 s, then it is gone');
    expect(title, findsOneWidget, reason: 'a pass does not close the check-in: the server may still answer');
    await cleanUp(tester);
  });

  livenessTest('retry: the amber sheet shows the server\'s liveness_reason; Try Again goes back to the mic', (tester) async {
    await boot(tester);
    await speak(tester);
    await receive(tester, {
      'liveness': 'retry',
      'liveness_reason': 'Too much background noise - find a quieter spot',
    });
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Let\'s try that again'), findsOneWidget);
    expect(find.text('Too much background noise - find a quieter spot'), findsOneWidget);
    expect(find.text('Attempt 2 of 3'), findsOneWidget);
    expect(find.text('Voice verified'), findsNothing);

    await tester.tap(find.text('Try Again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Try Again'), findsNothing, reason: 'the sheet closed');
    expect(title, findsOneWidget);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget, reason: 'the sheet is back on the prompt with the mic');
    await cleanUp(tester);
  });

  livenessTest('retry with liveness_reason null: the gentle fallback sentence', (tester) async {
    await boot(tester);
    await speak(tester);
    await receive(tester, {'liveness': 'retry', 'liveness_reason': null});
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('We couldn\'t verify that recording. Please try once more.'), findsOneWidget);
    await tester.tap(find.text('Try Again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await cleanUp(tester);
  });

  livenessTest('the old "reason" key shows nothing: only liveness_reason is read', (tester) async {
    await boot(tester);
    await speak(tester);
    await receive(tester, {'liveness': 'retry', 'reason': 'from the old key'});
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('from the old key'), findsNothing);
    expect(find.text('We couldn\'t verify that recording. Please try once more.'), findsOneWidget);
    await tester.tap(find.text('Try Again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await cleanUp(tester);
  });

  livenessTest('fail: the red sheet; Continue closes the check-in', (tester) async {
    await boot(tester);
    await speak(tester);
    await receive(tester, {'liveness': 'fail', 'liveness_reason': null});
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Unable to verify voice'), findsOneWidget);
    expect(find.text('Your check-in has been escalated to dispatch.'), findsOneWidget);
    expect(find.text('Try Again'), findsNothing);

    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Unable to verify voice'), findsNothing);
    expect(title, findsNothing, reason: 'the escalation is the server\'s: the check-in sheet is closed');
    expect(ArsbCheckinOverlay.isShowing, isFalse);
    await cleanUp(tester);
  });

  livenessTest('three retries in a row end in the fail sheet (attempt counter)', (tester) async {
    await boot(tester);
    for (var i = 0; i < 2; i++) {
      await speak(tester);
      await receive(tester, {'liveness': 'retry', 'liveness_reason': 'Too quiet - speak a little louder'});
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Attempt ${i + 2} of 3'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    await speak(tester);
    await receive(tester, {'liveness': 'retry', 'liveness_reason': 'Too quiet - speak a little louder'});
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Unable to verify voice'), findsOneWidget, reason: 'a retry on the last attempt is a failure');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await cleanUp(tester);
  });

  livenessTest('a retry sheet is taken down when the check-in ends behind it', (tester) async {
    await boot(tester);
    await speak(tester);
    await receive(tester, {'liveness': 'retry', 'liveness_reason': 'Too quiet - speak a little louder'});
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Try Again'), findsOneWidget);

    ArsbCheckinOverlay.hide(); // the ride ended
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Try Again'), findsNothing);
    expect(title, findsNothing);
    expect(Get.isRegistered<LivenessFlowController>(tag: 'arsb-checkin-liveness'), isFalse);
    await cleanUp(tester);
  });

  livenessTest('flag off: a LIVENESS frame changes nothing on screen', (tester) async {
    await boot(tester, flag: false);
    await speak(tester);
    await receive(tester, {'liveness': 'retry', 'liveness_reason': 'Too quiet - speak a little louder'});
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Try Again'), findsNothing);
    expect(find.text('Too quiet - speak a little louder'), findsNothing);
    expect(title, findsOneWidget);
    expect(Get.isRegistered<LivenessFlowController>(tag: 'arsb-checkin-liveness'), isFalse);
    await cleanUp(tester);
  });

  livenessTest('an unreadable verdict is dropped and shows nothing', (tester) async {
    await boot(tester);
    await speak(tester);
    await receive(tester, {'liveness': 'maybe', 'liveness_reason': 'x'});
    await receive(tester, {'liveness_reason': 'x'});
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Try Again'), findsNothing);
    expect(find.text('Voice verified'), findsNothing);
    expect(title, findsOneWidget);
    await cleanUp(tester);
  });

  livenessTest('a LIVENESS frame with no check-in open is ignored', (tester) async {
    await boot(tester);
    ArsbCheckinOverlay.hide();
    await tester.pump();
    await tester.pump();
    await receive(tester, {'liveness': 'fail', 'liveness_reason': null});
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Unable to verify voice'), findsNothing);
    await cleanUp(tester);
  });
}
