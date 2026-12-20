import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/services/arsb_voice_player.dart';
import 'package:riden_driver_app/widgets/arsb_checkin_overlay.dart';
import 'package:riden_driver_app/widgets/arsb_toast_card.dart';
import 'package:riden_driver_app/widgets/arsb_top_layer.dart';
import 'package:riden_driver_app/widgets/geofence_alert_banner.dart';

import 'support/fake_audio.dart';
import 'support/fake_timers.dart';

/// A phone-sized screen, so layouts are checked at the size drivers use.
void usePhoneSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Widget app(Widget home) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, child) => GetMaterialApp(theme: ThemeData.dark(), home: home),
    );

ArsbGeofenceAlert geofence({String zone = 'Richardson Airport', double? distance = 120, String? severity}) =>
    ArsbGeofenceAlert(zoneName: zone, restriction: 'airport_tnc', distanceM: distance, severity: severity);


/// A widget test that always removes whatever banners and sheets it left up
/// before the framework's "no timers pending" check runs (which is before
/// tearDown does).
void overlayTest(String description, Future<void> Function(WidgetTester tester) body) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      ArsbTopLayer.hideAll();
      ArsbCheckinOverlay.hide();
      await tester.pump();
      await tester.pump();
    }
  });
}

void main() {
  setUp(() {
    GeofenceAlertBanner.silent = true;
  });

  tearDown(() async {
    ArsbTopLayer.hideAll();
    ArsbCheckinOverlay.hide();
    Get.reset();
  });

  // ─────────────────────── geofence card & top layer ────────────────────────
  group('GeofenceAlertCard', () {
    testWidgets('shows the zone, what is restricted and the distance', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: GeofenceAlertCard(alert: geofence(), onClose: () {}),
        ),
      ));
      expect(find.text('Richardson Airport'), findsOneWidget);
      expect(find.text('Airport pickup zone · 120 m to the boundary'), findsOneWidget);
    });

    testWidgets('omits the distance when the server gave none', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(body: GeofenceAlertCard(alert: geofence(distance: null), onClose: () {})),
      ));
      expect(find.text('Airport pickup zone'), findsOneWidget);
    });

    testWidgets('never blocks the map: touches pass through, only × is tappable', (tester) async {
      var underneath = 0;
      var closed = 0;
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => underneath++,
                  child: const SizedBox.expand(),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: GeofenceAlertCard(alert: geofence(), onClose: () => closed++),
              ),
            ],
          ),
        ),
      ));

      await tester.tap(find.text('Richardson Airport'), warnIfMissed: false);
      expect(underneath, 1, reason: 'the "map" under the banner got the touch');
      expect(closed, 0);

      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(closed, 1);
      expect(underneath, 1, reason: 'closing did not also tap the map');
    });

    testWidgets('long names stay on one line and do not overflow', (tester) async {
      tester.view.physicalSize = const Size(320 * 2, 568 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: GeofenceAlertCard(
            alert: geofence(zone: 'The Forks National Historic Site Pedestrian Plaza and Market'),
            onClose: () {},
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders in the light theme too', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.light(),
        home: Scaffold(body: GeofenceAlertCard(alert: geofence(severity: 'critical'), onClose: () {})),
      ));
      expect(tester.takeException(), isNull);
    });
  });

  group('ArsbTopLayer', () {
    Future<void> boot(WidgetTester tester) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(app(const Scaffold(body: Center(child: Text('map')))));
    }

    overlayTest('shows a banner and removes it after its duration', (tester) async {
      await boot(tester);
      ArsbTopLayer.show(
        key: 'a',
        duration: const Duration(seconds: 2),
        builder: (_) => const Text('Banner A'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Banner A'), findsOneWidget);
      expect(ArsbTopLayer.isShowing('a'), isTrue);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('Banner A'), findsNothing);
      expect(ArsbTopLayer.count, 0);
    });

    overlayTest('the same key replaces the banner and restarts its timer', (tester) async {
      await boot(tester);
      ArsbTopLayer.show(key: 'a', duration: const Duration(seconds: 4), builder: (_) => const Text('first'));
      await tester.pump(const Duration(seconds: 3));
      ArsbTopLayer.show(key: 'a', duration: const Duration(seconds: 4), builder: (_) => const Text('second'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('first'), findsNothing);
      expect(find.text('second'), findsOneWidget);
      expect(ArsbTopLayer.count, 1);

      // 3 s after the replacement the OLD timer (1 s remaining) would have
      // fired; the replacement must still be up.
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('second'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('second'), findsNothing);
    });

    overlayTest('banners stack by priority, then by arrival', (tester) async {
      await boot(tester);
      ArsbTopLayer.show(key: 'low', priority: 5, builder: (_) => const Text('low'));
      ArsbTopLayer.show(key: 'high', priority: 0, builder: (_) => const Text('high'));
      ArsbTopLayer.show(key: 'mid1', priority: 2, builder: (_) => const Text('mid1'));
      ArsbTopLayer.show(key: 'mid2', priority: 2, builder: (_) => const Text('mid2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      double y(String t) => tester.getTopLeft(find.text(t)).dy;
      expect(y('high'), lessThan(y('mid1')));
      expect(y('mid1'), lessThan(y('mid2')));
      expect(y('mid2'), lessThan(y('low')));
    });

    overlayTest('hide removes one banner, hideAll removes the lot', (tester) async {
      await boot(tester);
      ArsbTopLayer.show(key: 'a', builder: (_) => const Text('A'));
      ArsbTopLayer.show(key: 'b', builder: (_) => const Text('B'));
      await tester.pump();
      ArsbTopLayer.hide('a');
      await tester.pump();
      expect(find.text('A'), findsNothing);
      expect(find.text('B'), findsOneWidget);
      ArsbTopLayer.hideAll();
      await tester.pump();
      expect(find.text('B'), findsNothing);
      expect(ArsbTopLayer.count, 0);
    });

    overlayTest('hiding something that is not there is harmless', (tester) async {
      await boot(tester);
      ArsbTopLayer.hide('nothing');
      ArsbTopLayer.hideAll();
      expect(ArsbTopLayer.count, 0);
    });

    overlayTest('a toast without onTap lets touches through; with onTap it takes them', (tester) async {
      await boot(tester);
      var map = 0;
      var tapped = 0;
      // Put a tappable "map" under everything.
      await tester.pumpWidget(app(Scaffold(
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => map++,
          child: const SizedBox.expand(),
        ),
      )));
      ArsbTopLayer.show(
        key: 'quiet',
        priority: 1,
        builder: (_) => const ArsbToastCard(icon: Icons.info_outline, title: 'Quiet toast'),
      );
      ArsbTopLayer.show(
        key: 'tappable',
        priority: 2,
        builder: (_) => ArsbToastCard(
          icon: Icons.info_outline,
          title: 'Tappable toast',
          onTap: () => tapped++,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Quiet toast'), warnIfMissed: false);
      expect(map, 1);
      expect(tapped, 0);
      await tester.tap(find.text('Tappable toast'));
      expect(tapped, 1);
      expect(map, 1, reason: 'the tappable toast kept its touch');
    });
  });

  group('GeofenceAlertBanner', () {
    Future<void> boot(WidgetTester tester) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(app(const Scaffold(body: SizedBox.expand())));
    }

    overlayTest('appears, then dismisses itself after 8 seconds', (tester) async {
      await boot(tester);
      GeofenceAlertBanner.show(geofence());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Richardson Airport'), findsOneWidget);
      expect(GeofenceAlertBanner.isShowing, isTrue);

      await tester.pump(const Duration(seconds: 7));
      expect(find.text('Richardson Airport'), findsOneWidget, reason: 'still up at ~7.3 s');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Richardson Airport'), findsNothing);
      expect(GeofenceAlertBanner.isShowing, isFalse);
    });

    overlayTest('a newer alert replaces it and gets its own 8 seconds', (tester) async {
      await boot(tester);
      GeofenceAlertBanner.show(geofence(zone: 'School A'));
      await tester.pump(const Duration(seconds: 6));
      GeofenceAlertBanner.show(geofence(zone: 'Hospital B'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('School A'), findsNothing);
      expect(find.text('Hospital B'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5)); // 5.3 s after the new one
      expect(find.text('Hospital B'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.text('Hospital B'), findsNothing);
    });

    overlayTest('the × dismisses it', (tester) async {
      await boot(tester);
      GeofenceAlertBanner.show(geofence());
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(find.text('Richardson Airport'), findsNothing);
    });

    overlayTest('sits above a coaching tip', (tester) async {
      await boot(tester);
      ArsbCheckinOverlay.showCoaching(const ArsbCoaching(text: 'Nice smooth braking.'));
      GeofenceAlertBanner.show(geofence());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.getTopLeft(find.text('Richardson Airport')).dy,
        lessThan(tester.getTopLeft(find.text('Nice smooth braking.')).dy),
      );
    });
  });

  // ─────────────────── coaching banner & nudge toast ────────────────────────
  group('coaching and nudges', () {
    Future<void> boot(WidgetTester tester) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(app(const Scaffold(body: SizedBox.expand())));
    }

    overlayTest('a coaching tip is a quiet banner that goes away by itself', (tester) async {
      await boot(tester);
      ArsbCheckinOverlay.showCoaching(const ArsbCoaching(text: 'Brake a little earlier for lights.'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Driving tip'), findsOneWidget);
      expect(find.text('Brake a little earlier for lights.'), findsOneWidget);

      await tester.pump(const Duration(seconds: 9));
      await tester.pump();
      expect(find.text('Brake a little earlier for lights.'), findsNothing);
    });

    overlayTest('a standalone NUDGE shows a toast and is spoken', (tester) async {
      await boot(tester);
      final backend = FakeAudioBackend();
      ArsbCheckinOverlay.onNudge(
        const ArsbNudge(text: 'Everything okay? Just checking in.', audioB64: ''),
        player: ArsbVoicePlayer(backend),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Everything okay? Just checking in.'), findsOneWidget);
      expect(backend.spoken.single.text, 'Everything okay? Just checking in.');

      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(find.text('Everything okay? Just checking in.'), findsNothing);
    });

    overlayTest('a NUDGE with audio plays it (and shows the text)', (tester) async {
      await boot(tester);
      final backend = FakeAudioBackend();
      ArsbCheckinOverlay.onNudge(
        ArsbNudge(text: 'Great — thanks.', audioB64: base64Encode([1, 2, 3])),
        player: ArsbVoicePlayer(backend),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(backend.played.single.bytes, [1, 2, 3]);
      expect(find.text('Great — thanks.'), findsOneWidget);
    });

    overlayTest('an audio-only NUDGE plays without a toast', (tester) async {
      await boot(tester);
      final backend = FakeAudioBackend();
      ArsbCheckinOverlay.onNudge(
        ArsbNudge(text: '', audioB64: base64Encode([9])),
        player: ArsbVoicePlayer(backend),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(backend.played, hasLength(1));
      expect(ArsbTopLayer.isShowing('nudge'), isFalse);
    });

    overlayTest('an empty NUDGE with no check-in open does nothing', (tester) async {
      await boot(tester);
      final backend = FakeAudioBackend();
      ArsbCheckinOverlay.onNudge(const ArsbNudge(text: '', audioB64: ''), player: ArsbVoicePlayer(backend));
      await tester.pump();
      expect(backend.played, isEmpty);
      expect(backend.spoken, isEmpty);
      expect(ArsbTopLayer.count, 0);
    });
  });

  // ───────────────────────── the check-in sheet ─────────────────────────────
  group('ArsbCheckinOverlay', () {
    late FakeRecorder recorder;
    late FakeAudioBackend backend;
    late FakeClock clock;
    late List<Uint8List> sent;
    bool sendOk = true;
    int confirms = 0;
    bool confirmOk = true;

    ArsbCheckInRequest request({
      String text = 'Riden safety check. Please say maple.',
      String word = 'maple',
      int within = 30,
    }) =>
        ArsbCheckInRequest(
          rideId: 'r1',
          text: text,
          audioB64: '',
          challengeWord: word,
          respondWithinS: within,
        );

    Future<void> showCheckIn(WidgetTester tester, {ArsbCheckInRequest? req}) async {
      usePhoneSurface(tester);
      recorder = FakeRecorder();
      backend = FakeAudioBackend();
      clock = FakeClock();
      sent = [];
      sendOk = true;
      confirms = 0;
      confirmOk = true;
      await tester.pumpWidget(app(const Scaffold(body: Center(child: Text('map')))));
      ArsbCheckinOverlay.show(
        req ?? request(),
        recorder: recorder,
        player: ArsbVoicePlayer(backend),
        sendAudio: (wav) {
          sent.add(wav);
          return sendOk;
        },
        sendConfirm: () {
          confirms++;
          return confirmOk;
        },
        language: 'en-CA',
        now: clock.call,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    final title = find.text('Riden Safety Check — please respond');
    Finder mic() => find.byIcon(Icons.mic_rounded);

    overlayTest('shows the check-in, the challenge word, and speaks the prompt', (tester) async {
      await showCheckIn(tester);
      expect(title, findsOneWidget);
      expect(find.text('Riden safety check. Please say maple.'), findsOneWidget);
      expect(find.text('Say: maple', findRichText: true), findsOneWidget);
      expect(find.text('Hold to speak'), findsOneWidget);
      expect(mic(), findsOneWidget);
      expect(ArsbCheckinOverlay.isShowing, isTrue);
      expect(backend.spoken.single.text, 'Riden safety check. Please say maple.');
      expect(backend.spoken.single.language, 'en-CA');
      ArsbCheckinOverlay.hide();
      await tester.pump();
    });

    overlayTest('the map underneath stays visible and tappable above the sheet', (tester) async {
      await showCheckIn(tester);
      expect(find.text('map'), findsOneWidget);
      // The sheet is anchored to the bottom, not full-screen.
      final sheetTop = tester.getTopLeft(title).dy;
      expect(sheetTop, greaterThan(300));
      ArsbCheckinOverlay.hide();
      await tester.pump();
    });

    overlayTest('hold the mic, speak, release: the reply is sent', (tester) async {
      await showCheckIn(tester);
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Listening… release to send'), findsOneWidget);
      expect(recorder.log, contains('start'));

      clock.advance(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(sent, hasLength(1));
      expect(find.text('Checking your reply…'), findsOneWidget);
      ArsbCheckinOverlay.hide();
      await tester.pump();
    });

    overlayTest('a quick tap says to hold the button', (tester) async {
      await showCheckIn(tester);
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      clock.advance(const Duration(milliseconds: 150));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(sent, isEmpty);
      expect(find.text('Hold the button while you speak.'), findsOneWidget);
      ArsbCheckinOverlay.hide();
      await tester.pump();
    });

    overlayTest('a spoken reply: silence keeps the sheet up; it ends neutrally when the window closes', (tester) async {
      await showCheckIn(tester);
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      clock.advance(const Duration(seconds: 2));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Checking your reply…'), findsOneWidget);

      // The old 8 s grace is long gone; the sheet is still up and NOT thankful.
      await tester.pump(const Duration(seconds: 12));
      expect(title, findsOneWidget);
      expect(find.text('Thanks — you\'re all set'), findsNothing);
      expect(find.text('Checking your reply…'), findsOneWidget);

      // The whole 30 s window runs out with no objection.
      await tester.pump(const Duration(seconds: 19));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Check-in ended'), findsOneWidget);
      expect(find.text('Thanks — you\'re all set'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      await tester.pump();
      expect(title, findsNothing);
    });

    overlayTest('a NUDGE after a spoken reply sends the driver back to the prompt, not to a green check', (tester) async {
      await showCheckIn(tester);
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      clock.advance(const Duration(seconds: 2));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      ArsbCheckinOverlay.onNudge(
        const ArsbNudge(text: 'Sorry, I didn\'t catch that.', audioB64: '', retry: true),
        player: ArsbVoicePlayer(backend),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Thanks — you\'re all set'), findsNothing);
      expect(find.text('Sorry, I didn\'t catch that.'), findsOneWidget);
      expect(find.text('Hold to speak'), findsOneWidget, reason: 'the mic is enabled again');
      expect(title, findsOneWidget, reason: 'the check-in is still open');

      // ...and a second attempt goes through.
      final again = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      clock.advance(const Duration(seconds: 2));
      await again.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(sent, hasLength(2));
    });

    overlayTest('a server ERROR is shown in the open sheet', (tester) async {
      await showCheckIn(tester);
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      clock.advance(const Duration(seconds: 2));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      ArsbCheckinOverlay.onServerError(const ArsbServerError(code: ArsbErrorCode.badAudio));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('use that recording'), findsOneWidget);

      ArsbCheckinOverlay.onServerError(const ArsbServerError(code: ArsbErrorCode.noOpenCheckin));
      await tester.pump();
      await tester.pump();
      expect(title, findsNothing, reason: 'no_open_checkin closes it quietly');
    });

    overlayTest('the same check-in sent again keeps the sheet (and a recording) and restarts the clock', (tester) async {
      await showCheckIn(tester);
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Listening… release to send'), findsOneWidget);
      final promptsBefore = backend.spoken.length;
      final cancelsBefore = recorder.count('cancel');

      ArsbCheckinOverlay.show(
        request(within: 45),
        recorder: FakeRecorder(),
        player: ArsbVoicePlayer(FakeAudioBackend()),
        sendAudio: (_) => true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Listening… release to send'), findsOneWidget, reason: 'still recording');
      expect(backend.spoken.length, promptsBefore, reason: 'the prompt was not replayed');
      expect(recorder.count('cancel'), cancelsBefore, reason: 'the recording was not cancelled');

      // The window is now 45 s: still up at 40 s.
      await tester.pump(const Duration(seconds: 40));
      expect(title, findsOneWidget);
      await gesture.up();
      await tester.pump();
    });

    overlayTest('a small "I\'m OK — tap to confirm" button sits under the mic', (tester) async {
      await showCheckIn(tester);
      expect(find.text('I\'m OK — tap to confirm'), findsOneWidget);

      await tester.tap(find.text('I\'m OK — tap to confirm'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(confirms, 1);
      expect(sent, isEmpty, reason: 'no audio for a tap-confirm');
      expect(recorder.log, isNot(contains('start')));
      expect(find.text('Checking your reply…'), findsOneWidget);
      expect(find.text('I\'m OK — tap to confirm'), findsNothing, reason: 'it is spent');

      ArsbCheckinOverlay.onNudge(
        const ArsbNudge(text: '', audioB64: ''),
        player: ArsbVoicePlayer(backend),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Thanks — you\'re all set'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      await tester.pump();
      expect(title, findsNothing);
    });

    overlayTest('tap-to-confirm with no NUDGE still ends in the thanks after 8 s', (tester) async {
      await showCheckIn(tester);
      await tester.tap(find.text('I\'m OK — tap to confirm'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 7));
      expect(find.text('Thanks — you\'re all set'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Thanks — you\'re all set'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump();
      expect(title, findsNothing);
    });

    overlayTest('if the confirm cannot be sent the driver is told, and can try again', (tester) async {
      await showCheckIn(tester);
      confirmOk = false;
      await tester.tap(find.text('I\'m OK — tap to confirm'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('Check your connection'), findsOneWidget);
      expect(title, findsOneWidget);

      confirmOk = true;
      await tester.tap(find.text('I\'m OK — tap to confirm'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(confirms, 2);
      expect(find.text('Checking your reply…'), findsOneWidget);
    });

    overlayTest('mic off + connected: "I\'m OK" sends a CONFIRM instead of closing', (tester) async {
      await showCheckIn(tester);
      recorder.access = false;
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pump();
      expect(find.text('Microphone access is off'), findsOneWidget);

      await tester.tap(find.text('I\'m OK'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(confirms, 1);
      expect(find.text('Checking your reply…'), findsOneWidget);
      expect(title, findsOneWidget, reason: 'stays up for the server\'s ack');
    });

    overlayTest('goes away by itself when the response window runs out', (tester) async {
      await showCheckIn(tester, req: request(within: 30));
      await tester.pump(const Duration(seconds: 29));
      expect(title, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.pump();
      expect(title, findsNothing);
      expect(ArsbCheckinOverlay.isShowing, isFalse);
      expect(recorder.log, contains('cancel'), reason: 'the mic is released');
    });

    overlayTest('respond_within_s sets the window', (tester) async {
      await showCheckIn(tester, req: request(within: 10));
      await tester.pump(const Duration(seconds: 9));
      expect(title, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.pump();
      expect(title, findsNothing);
    });

    overlayTest('microphone off and no open socket: "I\'m OK" closes with a note', (tester) async {
      await showCheckIn(tester);
      recorder.access = false;
      confirmOk = false; // no verified socket to send a CONFIRM on
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pump();

      expect(find.text('Microphone access is off'), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
      expect(find.text('I\'m OK'), findsOneWidget);
      expect(recorder.log, isNot(contains('start')));

      await tester.tap(find.text('Open Settings'));
      await tester.pump();
      expect(recorder.log, contains('settings'));

      await tester.tap(find.text('I\'m OK'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(title, findsNothing);
      expect(sent, isEmpty, reason: 'calls no backend');
      expect(find.text('Noted — thank you'), findsOneWidget);
      // Let the snackbar run its course.
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 1));
    });

    overlayTest('a newer check-in replaces the one on screen', (tester) async {
      await showCheckIn(tester, req: request(word: 'maple'));
      ArsbCheckinOverlay.show(
        request(word: 'cedar'),
        recorder: FakeRecorder(),
        player: ArsbVoicePlayer(FakeAudioBackend()),
        sendAudio: (_) => true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(title, findsOneWidget);
      expect(find.text('Say: cedar', findRichText: true), findsOneWidget);
      expect(find.text('Say: maple', findRichText: true), findsNothing);
      ArsbCheckinOverlay.hide();
      await tester.pump();
    });

    overlayTest('hide() (the ride ended) removes it', (tester) async {
      await showCheckIn(tester);
      ArsbCheckinOverlay.hide();
      await tester.pump();
      await tester.pump();
      expect(title, findsNothing);
      expect(ArsbCheckinOverlay.isShowing, isFalse);
    });

    overlayTest('a check-in with only a word still shows it', (tester) async {
      await showCheckIn(tester, req: request(text: '', word: 'willow'));
      expect(find.text('Say: willow', findRichText: true), findsOneWidget);
      ArsbCheckinOverlay.hide();
      await tester.pump();
    });

    overlayTest('fits a small phone without overflowing, even with the mic-off panel', (tester) async {
      tester.view.physicalSize = const Size(320 * 2, 568 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      recorder = FakeRecorder()..access = false;
      backend = FakeAudioBackend();
      clock = FakeClock();
      await tester.pumpWidget(app(const Scaffold(body: SizedBox.expand())));
      ArsbCheckinOverlay.show(
        request(text: 'Riden safety check. Please say the word shown below, clearly, to confirm you are OK.'),
        recorder: recorder,
        player: ArsbVoicePlayer(backend),
        sendAudio: (_) => true,
        now: clock.call,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);

      final gesture = await tester.startGesture(tester.getCenter(find.byIcon(Icons.mic_rounded)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pump();
      expect(find.text('Microphone access is off'), findsOneWidget);
      expect(tester.takeException(), isNull);
      ArsbCheckinOverlay.hide();
      await tester.pump();
    });
  });
}
