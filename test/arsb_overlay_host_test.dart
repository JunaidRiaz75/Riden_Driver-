// The overlay host wires the check-in socket (ArsbWsService) to what the driver
// sees and hears: the check-in sheet, the geofence / coaching banners, the nudge
// toast. The host is flag-agnostic (see arsb_overlay_host_gate_test.dart for
// when HomeScreen attaches it).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/services/arsb_voice_player.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/widgets/arsb_checkin_overlay.dart';
import 'package:riden_driver_app/widgets/arsb_overlay_host.dart';
import 'package:riden_driver_app/widgets/arsb_top_layer.dart';
import 'package:riden_driver_app/widgets/geofence_alert_banner.dart';

import 'support/fake_arsb_socket.dart';
import 'support/fake_audio.dart';
import 'support/fake_timers.dart';

void usePhone(WidgetTester tester, {double w = 390, double h = 844, double dpr = 3}) {
  tester.view.physicalSize = Size(w * dpr, h * dpr);
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
}

Widget app(Widget home, {ThemeData? theme}) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, child) => GetMaterialApp(theme: theme ?? ThemeData.dark(), home: home),
    );

String frame(Map<String, dynamic> m) => jsonEncode(m);

/// After a message arrives on a stream: one frame to deliver it and build what
/// it shows, then time for the slide-in to finish.
Future<void> settleMessage(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Always cleans up what a test left on screen before the "no pending timers"
/// check runs.
void screenTest(String description, Future<void> Function(WidgetTester tester) body) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      ArsbTopLayer.hideAll();
      ArsbCheckinOverlay.hide();
      Get.closeAllSnackbars();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
  });
}

// ─────────────────────────── consent test plumbing ──────────────────────────

class Reply {
  const Reply(this.status, [this.body = '']);
  final int status;
  final String body;
}

class FakeConsentTransport {
  final List<Object> replies = [];
  final List<({String method, String? body})> calls = [];
  Completer<void>? gate;

  Future<http.Response> call(String method, Uri url, {String? body}) async {
    calls.add((method: method, body: body));
    final g = gate;
    if (g != null) {
      gate = null;
      await g.future;
    }
    final next = replies.removeAt(0);
    if (next is Reply) return http.Response(next.body, next.status);
    throw next;
  }

  int get posts => calls.where((c) => c.method == 'POST').length;
}

String consentBody({bool given = true}) =>
    jsonEncode({
      'given': given,
      'locale': 'en-CA',
      'decided_at': '2026-10-01T12:00:00Z',
      'withdrawn_at': given ? null : '2026-10-01T12:00:00Z',
      'consent_text_version': 'v2',
      'current_text_version': 'v2',
      'needs_reconsent': false,
    });

ArsbVoiceConsentService consentService(FakeConsentTransport t) =>
    ArsbVoiceConsentService.custom(transport: t.call, languageCode: () => 'en');

void main() {
  setUp(() {
    GeofenceAlertBanner.silent = true;
  });

  tearDown(() {
    ArsbVoiceConsentService.I.clear();
    Get.reset();
  });

  // ───────────────────── overlay host: sockets -> screens ───────────────────
  group('ArsbOverlayHost', () {
    late FakeConnector connector;
    late FakeTimers timers;
    late FakeClock clock;
    late ArsbWsService ws;
    late ArsbOverlayHost host;
    late FakeRecorder recorder;
    late FakeAudioBackend backend;
    late FakeArsbSocket socket;
    late StreamController<bool> consentChanges;
    late FakeConsentTransport consentTransport;

    Future<void> boot(WidgetTester tester, {List<Object>? script}) async {
      usePhone(tester);
      socket = FakeArsbSocket();
      connector = FakeConnector(script ?? [socket]);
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
        consent: consentService(consentTransport = FakeConsentTransport()),
      );
      await tester.pumpWidget(app(const Scaffold(body: Center(child: Text('map')))));
      host.attach();
      await ws.connectToRide('r1', 'jwt');
      await tester.pump();
    }

    Future<void> cleanUp(WidgetTester tester) async {
      host.detach();
      await ws.dispose();
      unawaited(consentChanges.close()); // nothing listens; do not wait on it
    }

    final title = find.text('Riden Safety Check — please respond');

    screenTest('a CHECK_IN_REQUEST from the socket opens the check-in sheet', (tester) async {
      await boot(tester);
      socket.push(frame({
        'type': 'CHECK_IN_REQUEST',
        'ride_id': 'r1',
        'text': 'Riden safety check. Please say maple.',
        'challenge_word': 'maple',
        'respond_within_s': 30,
      }));
      await settleMessage(tester);

      expect(title, findsOneWidget);
      expect(find.text('Say: maple', findRichText: true), findsOneWidget);
      expect(backend.spoken.single.text, 'Riden safety check. Please say maple.');
      await cleanUp(tester);
    });

    screenTest('the driver\'s spoken reply goes up the socket as an AUDIO frame', (tester) async {
      await boot(tester);
      socket.push(frame({
        'type': 'CHECK_IN_REQUEST',
        'ride_id': 'r1',
        'text': 'Say maple',
        'challenge_word': 'maple',
      }));
      await settleMessage(tester);

      final gesture = await tester.startGesture(tester.getCenter(find.byIcon(Icons.mic_rounded)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      clock.advance(const Duration(seconds: 2));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final audio = socket.sent.map((s) => jsonDecode(s) as Map<String, dynamic>).toList();
      expect(audio, hasLength(1));
      expect(audio.single['type'], 'AUDIO');
      expect(audio.single['mime'], 'audio/wav');
      expect(base64Decode(audio.single['audio_b64'] as String), recorder.captured);
      await cleanUp(tester);
    });

    screenTest('a NUDGE after a spoken reply is an objection, not an ack', (tester) async {
      await boot(tester);
      socket.push(frame({'type': 'CHECK_IN_REQUEST', 'ride_id': 'r1', 'text': 'Say maple', 'challenge_word': 'maple'}));
      await settleMessage(tester);
      final gesture = await tester.startGesture(tester.getCenter(find.byIcon(Icons.mic_rounded)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      clock.advance(const Duration(seconds: 2));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      socket.push(frame({'type': 'NUDGE', 'text': 'Sorry, I didn\'t catch that.', 'retry': true}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Thanks — you\'re all set'), findsNothing);
      expect(find.text('Sorry, I didn\'t catch that.'), findsOneWidget);
      expect(title, findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await cleanUp(tester);
    });

    screenTest('server ERROR frames reach the open sheet; no_open_checkin closes it', (tester) async {
      await boot(tester);
      socket.push(frame({'type': 'CHECK_IN_REQUEST', 'ride_id': 'r1', 'text': 'Say maple', 'challenge_word': 'maple'}));
      await settleMessage(tester);

      socket.push(frame({'type': 'ERROR', 'code': 'rate_limited'}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('wait a moment'), findsOneWidget);

      socket.push(frame({'type': 'ERROR', 'code': 'no_open_checkin'}));
      await tester.pump();
      await tester.pump();
      expect(title, findsNothing);
      await cleanUp(tester);
    });

    screenTest('"I\'m OK — tap to confirm" sends {"type":"CONFIRM"} and the NUDGE ack says thanks', (tester) async {
      await boot(tester);
      socket.push(frame({'type': 'CHECK_IN_REQUEST', 'ride_id': 'r1', 'text': 'Say maple', 'challenge_word': 'maple'}));
      await settleMessage(tester);

      await tester.tap(find.text('I\'m OK — tap to confirm'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(socket.sent, ['{"type":"CONFIRM"}']);
      expect(recorder.log, isNot(contains('start')));

      socket.push(frame({'type': 'NUDGE', 'text': 'Thanks — marking you as OK.'}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Thanks — you\'re all set'), findsOneWidget);
      expect(find.text('Thanks — marking you as OK.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await cleanUp(tester);
    });

    screenTest('COACHING and GEOFENCE_ALERT appear as banners, the alert on top', (tester) async {
      await boot(tester);
      socket.push(frame({'type': 'COACHING', 'text': 'Smooth braking — nice.'}));
      socket.push(frame({
        'type': 'GEOFENCE_ALERT',
        'zone_name': 'Seven Oaks Hospital',
        'restriction': 'hospital',
        'distance_m': 90,
      }));
      await settleMessage(tester);

      expect(find.text('Smooth braking — nice.'), findsOneWidget);
      expect(find.text('Seven Oaks Hospital'), findsOneWidget);
      expect(find.text('Hospital emergency access · 90 m to the boundary'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Seven Oaks Hospital')).dy,
        lessThan(tester.getTopLeft(find.text('Smooth braking — nice.')).dy),
      );
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('Seven Oaks Hospital'), findsNothing);
      expect(find.text('Smooth braking — nice.'), findsNothing);
      await cleanUp(tester);
    });

    screenTest('turning voice check-ins off closes an open check-in at once', (tester) async {
      await boot(tester);
      socket.push(frame({
        'type': 'CHECK_IN_REQUEST',
        'ride_id': 'r1',
        'text': 'Say maple',
        'challenge_word': 'maple',
      }));
      await settleMessage(tester);
      expect(title, findsOneWidget);

      consentChanges.add(false); // the driver withdrew consent
      await tester.pump();
      await tester.pump();

      expect(title, findsNothing, reason: 'nothing more can be recorded once consent is withdrawn');
      expect(ArsbCheckinOverlay.isShowing, isFalse);
      expect(ws.state.value, ArsbWsState.awaitingConsent);
      expect(socket.closed, isTrue);
      await cleanUp(tester);
    });

    screenTest('voice_consent_required makes the app re-read its consent from the server', (tester) async {
      await boot(tester);
      consentTransport.replies.add(Reply(200, consentBody(given: false)));
      socket.push(frame({'type': 'CHECK_IN_REQUEST', 'ride_id': 'r1', 'text': 'Say maple', 'challenge_word': 'maple'}));
      await settleMessage(tester);

      socket.push(frame({'type': 'ERROR', 'code': 'voice_consent_required'}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(consentTransport.calls.where((c) => c.method == 'GET'), hasLength(1));
      expect(find.textContaining('turned off for your account'), findsOneWidget);
      await cleanUp(tester);
    });

    screenTest('a standalone NUDGE becomes a toast', (tester) async {
      await boot(tester);
      socket.push(frame({'type': 'NUDGE', 'text': 'Everything okay? Just checking in.'}));
      await settleMessage(tester);
      expect(find.text('Everything okay? Just checking in.'), findsOneWidget);
      expect(backend.spoken.single.text, 'Everything okay? Just checking in.');
      await cleanUp(tester);
    });

    screenTest('when the ride ends, the sheet and every banner go with it', (tester) async {
      await boot(tester);
      socket.push(frame({'type': 'CHECK_IN_REQUEST', 'ride_id': 'r1', 'text': 'Say maple', 'challenge_word': 'maple'}));
      socket.push(frame({'type': 'COACHING', 'text': 'Nice and smooth.'}));
      socket.push(frame({'type': 'GEOFENCE_ALERT', 'zone_name': 'School', 'restriction': 'school'}));
      await settleMessage(tester);
      expect(title, findsOneWidget);

      await ws.disconnect(); // the ride completed
      await tester.pump();
      await tester.pump();

      expect(title, findsNothing);
      expect(find.text('Nice and smooth.'), findsNothing);
      expect(find.text('School'), findsNothing);
      expect(ArsbCheckinOverlay.isShowing, isFalse);
      await cleanUp(tester);
    });

    screenTest('switching to another ride clears the old one\'s sheet', (tester) async {
      final first = FakeArsbSocket();
      await boot(tester, script: [first, FakeArsbSocket()]);
      first.push(frame({
        'type': 'CHECK_IN_REQUEST',
        'ride_id': 'r1',
        'text': 'Say maple',
        'challenge_word': 'maple',
      }));
      await settleMessage(tester);
      expect(title, findsOneWidget);

      await ws.connectToRide('r2', 'jwt');
      await tester.pump();
      await tester.pump();
      expect(title, findsNothing);
      expect(ArsbCheckinOverlay.isShowing, isFalse);
      await cleanUp(tester);
    });

    screenTest('returning to the app reconnects at once after a drop', (tester) async {
      final first = FakeArsbSocket();
      final second = FakeArsbSocket();
      await boot(tester, script: [first, second]);
      await first.serverClose(1006);
      await tester.pump();
      expect(ws.state.value, ArsbWsState.retrying);

      host.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();

      expect(ws.state.value, ArsbWsState.connected);
      expect(connector.attempts, 2);
      await cleanUp(tester);
    });

    screenTest('back after a long stay in the background: the socket is replaced, not trusted', (tester) async {
      final first = FakeArsbSocket();
      final second = FakeArsbSocket();
      await boot(tester, script: [first, second]);
      host.didChangeAppLifecycleState(AppLifecycleState.inactive);
      host.didChangeAppLifecycleState(AppLifecycleState.paused);
      clock.advance(const Duration(seconds: 40));
      host.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();

      expect(first.closed, isTrue);
      expect(connector.attempts, 2);
      expect(ws.state.value, ArsbWsState.connected);
      await cleanUp(tester);
    });

    screenTest('a quick trip out and back keeps the socket', (tester) async {
      final first = FakeArsbSocket();
      await boot(tester, script: [first, FakeArsbSocket()]);
      host.didChangeAppLifecycleState(AppLifecycleState.paused);
      clock.advance(const Duration(seconds: 3));
      host.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(first.closed, isFalse);
      expect(connector.attempts, 1);
      await cleanUp(tester);
    });

    screenTest('an inactive blip (app switcher, call banner) is not "away"', (tester) async {
      final first = FakeArsbSocket();
      await boot(tester, script: [first, FakeArsbSocket()]);
      host.didChangeAppLifecycleState(AppLifecycleState.inactive);
      clock.advance(const Duration(minutes: 5));
      host.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(first.closed, isFalse);
      expect(connector.attempts, 1);
      await cleanUp(tester);
    });

    screenTest('other lifecycle changes leave the connection alone', (tester) async {
      final first = FakeArsbSocket();
      await boot(tester, script: [first, FakeArsbSocket()]);
      await first.serverClose(1006);
      await tester.pump();
      host.didChangeAppLifecycleState(AppLifecycleState.paused);
      host.didChangeAppLifecycleState(AppLifecycleState.inactive);
      await tester.pump();
      expect(ws.state.value, ArsbWsState.retrying);
      expect(connector.attempts, 1);
      await cleanUp(tester);
    });

    screenTest('attach is idempotent and detach stops it reacting', (tester) async {
      await boot(tester);
      expect(host.isAttached, isTrue);
      host.attach();
      host.attach();
      socket.push(frame({'type': 'COACHING', 'text': 'Once only.'}));
      await settleMessage(tester);
      expect(find.text('Once only.'), findsOneWidget, reason: 'one banner, not three');

      host.detach();
      expect(host.isAttached, isFalse);
      socket.push(frame({'type': 'COACHING', 'text': 'After detach.'}));
      await settleMessage(tester);
      expect(find.text('After detach.'), findsNothing);
      await cleanUp(tester);
    });
  });
}
