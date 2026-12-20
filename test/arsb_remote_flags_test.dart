// The ARSB features can be switched on from the server (GET
// /config/client-flags) without a store build: each effective flag is
// build-time value || server value, a missing key is off, and the pieces that
// are wired once (overlay host, cards feed, voice socket, report polling)
// follow the flags when they arrive late or are switched off.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_remote_flags.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/services/arsb_flag_sync.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';
import 'package:riden_driver_app/services/driver_cards_feed.dart';
import 'package:riden_driver_app/widgets/arsb_overlay_host.dart';
import 'package:riden_driver_app/widgets/voice_consent_sheet.dart';

import 'support/fake_arsb_socket.dart';
import 'support/fake_timers.dart';

const _allOn = {
  'arsb_voice_checkin_enabled': true,
  'arsb_card_queue_enabled': true,
  'drive_report_enabled': true,
  'arsb_ui_liveness_enabled': true,
  'arsb_ui_ai_status_enabled': true,
};

class _FakeAuth extends GetxController implements AuthController {
  @override
  final RxBool isOnline = false.obs;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void _server(Map<String, Object?> body) => ClientConfig.parse(body).applyArsbFlags();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  tearDown(() {
    FeatureFlags.resetForTests();
    ArsbUiFlags.resetForTests();
    ClientConfigService.I.resetForTests();
  });

  group('parsing', () {
    test('each key is read; only a literal true is on', () {
      final on = ClientConfig.parse(_allOn);
      expect(on.arsbVoiceCheckin, isTrue);
      expect(on.arsbCardQueue, isTrue);
      expect(on.driveReport, isTrue);
      expect(on.arsbUiLiveness, isTrue);
      expect(on.arsbUiAiStatus, isTrue);

      final odd = ClientConfig.parse({
        'arsb_voice_checkin_enabled': 'true',
        'arsb_card_queue_enabled': 1,
        'drive_report_enabled': null,
        'arsb_ui_liveness_enabled': false,
        'arsb_ui_ai_status_enabled': const {'on': true},
      });
      expect(odd.arsbVoiceCheckin, isFalse);
      expect(odd.arsbCardQueue, isFalse);
      expect(odd.driveReport, isFalse);
      expect(odd.arsbUiLiveness, isFalse);
      expect(odd.arsbUiAiStatus, isFalse);
    });

    test('missing keys (an older API) are off', () {
      for (final c in [
        ClientConfig.parse(const {'routing_base_url': 'https://osrm.example'}),
        ClientConfig.parse(null),
        ClientConfig.empty,
      ]) {
        expect(c.arsbVoiceCheckin, isFalse);
        expect(c.arsbCardQueue, isFalse);
        expect(c.driveReport, isFalse);
        expect(c.arsbUiLiveness, isFalse);
        expect(c.arsbUiAiStatus, isFalse);
      }
    });
  });

  group('OR-merge with the build-time flags', () {
    test('defaults: everything off', () {
      expect(FeatureFlags.arsbVoiceCheckin, isFalse);
      expect(FeatureFlags.arsbCardQueue, isFalse);
      expect(FeatureFlags.driveReport, isFalse);
      expect(ArsbUiFlags.livenessFeedback, isFalse);
      expect(ArsbUiFlags.aiStatusIndicator, isFalse);
    });

    test('the server turns each one on, and off again', () {
      _server(_allOn);
      expect(FeatureFlags.arsbVoiceCheckin, isTrue);
      expect(FeatureFlags.arsbCardQueue, isTrue);
      expect(FeatureFlags.driveReport, isTrue);
      expect(ArsbUiFlags.livenessFeedback, isTrue);
      expect(ArsbUiFlags.aiStatusIndicator, isTrue);

      _server(const {});
      expect(FeatureFlags.arsbVoiceCheckin, isFalse);
      expect(FeatureFlags.arsbCardQueue, isFalse);
      expect(FeatureFlags.driveReport, isFalse);
      expect(ArsbUiFlags.livenessFeedback, isFalse);
      expect(ArsbUiFlags.aiStatusIndicator, isFalse);
    });

    test('a flag the build switched on stays on whatever the server says', () {
      FeatureFlags.arsbVoiceCheckin = true;
      ArsbUiFlags.aiStatusIndicator = true;
      _server(const {
        'arsb_voice_checkin_enabled': false,
        'arsb_ui_ai_status_enabled': false,
      });
      expect(FeatureFlags.arsbVoiceCheckin, isTrue);
      expect(ArsbUiFlags.aiStatusIndicator, isTrue);
      // ...and the others still follow the server.
      expect(FeatureFlags.driveReport, isFalse);
      _server(const {'drive_report_enabled': true});
      expect(FeatureFlags.driveReport, isTrue);
      expect(FeatureFlags.arsbVoiceCheckin, isTrue);
    });

    test('flags that are not server-switchable are untouched', () {
      _server(_allOn);
      expect(FeatureFlags.tipCelebration, isFalse);
      expect(FeatureFlags.offlineActionQueue, isFalse);
      expect(ArsbUiFlags.riskChallenge, isFalse);
      expect(ArsbUiFlags.matchingHints, isFalse);
    });

    test('resetForTests forgets the server answer', () {
      _server(_allOn);
      FeatureFlags.resetForTests();
      expect(FeatureFlags.arsbVoiceCheckin, isFalse);
      expect(ArsbUiFlags.livenessFeedback, isFalse);
    });
  });

  group('ClientConfigService hands each good answer to ArsbRemoteFlags', () {
    late Object? body;
    late bool fail;
    late DateTime now;
    late int notified;
    void listener() => notified++;

    setUp(() {
      body = _allOn;
      fail = false;
      now = DateTime(2026, 10, 26, 9);
      notified = 0;
      ClientConfigService.marketId = () => '';
      ClientConfigService.clock = () => now;
      ClientConfigService.fetcher = () async {
        if (fail) throw StateError('offline');
        return body;
      };
      ArsbRemoteFlags.I.addListener(listener);
    });

    tearDown(() => ArsbRemoteFlags.I.removeListener(listener));

    test('a late answer switches the features on and notifies once', () async {
      expect(FeatureFlags.arsbVoiceCheckin, isFalse);
      await ClientConfigService.I.refresh();
      expect(FeatureFlags.arsbVoiceCheckin, isTrue);
      expect(FeatureFlags.arsbCardQueue, isTrue);
      expect(ArsbUiFlags.aiStatusIndicator, isTrue);
      expect(notified, 1);

      // The same answer again: no change, no notification.
      now = now.add(ClientConfigService.ttl + const Duration(seconds: 1));
      await ClientConfigService.I.refresh();
      expect(notified, 1);
    });

    test('a failed fetch keeps the last answer; a later one without the keys turns them off',
        () async {
      await ClientConfigService.I.refresh();
      expect(FeatureFlags.driveReport, isTrue);

      fail = true;
      now = now.add(ClientConfigService.ttl + const Duration(seconds: 1));
      await ClientConfigService.I.refresh();
      expect(FeatureFlags.driveReport, isTrue);

      fail = false;
      body = const {'routing_base_url': 'https://osrm.example'};
      now = now.add(ClientConfigService.ttl + const Duration(seconds: 1));
      await ClientConfigService.I.refresh();
      expect(FeatureFlags.driveReport, isFalse);
      expect(FeatureFlags.arsbVoiceCheckin, isFalse);
      expect(notified, 2);
    });

    test('a malformed body changes nothing', () async {
      body = 'not json';
      await ClientConfigService.I.refresh();
      expect(FeatureFlags.arsbVoiceCheckin, isFalse);
      expect(notified, 0);
    });
  });

  group('ArsbFlagSync: wired-once pieces follow the flags', () {
    late FakeArsbSocket socket;
    late ArsbWsService ws;
    late DriveReportService reports;
    late ArsbCardQueue queue;
    late ArsbOverlayHost host;
    late ArsbFlagSync sync;
    late List<String> cardReads;

    setUp(() {
      socket = FakeArsbSocket();
      ws = ArsbWsService.custom(
        connector: FakeConnector([socket]).call,
        timer: FakeTimers().create,
        consentGiven: () async => true,
        latestToken: () => 'tok',
        logger: (_) {},
      );
      reports = DriveReportService.custom(
        fetch: (_) async => const DriveReportFetchFailed(),
        timer: FakeTimers().create,
      );
      queue = ArsbCardQueue(haptic: (_) {}, timer: (d, f) => Timer(d, f));
      host = ArsbOverlayHost.custom(ws: ws, reports: reports);
      cardReads = [];
      Get.put<AuthController>(_FakeAuth());
      DriverCardsFeed.queue = () => queue;
      DriverCardsFeed.position = () => null;
      DriverCardsFeed.fetcher = (lat, lng) async {
        cardReads.add('read');
        return '{"cards": []}';
      };
      sync = ArsbFlagSync(
        host: host,
        feed: DriverCardsFeed.I,
        ws: ws,
        reports: reports,
        queue: queue,
      );
    });

    tearDown(() async {
      sync.resetForTests();
      host.detach();
      DriverCardsFeed.I.resetForTests();
      await ws.dispose();
      await reports.dispose();
      queue.dispose();
      Get.reset();
    });

    test('flags off: nothing is attached', () {
      sync.start();
      expect(host.isAttached, isFalse);
      expect(DriverCardsFeed.I.isAttached, isFalse);
    });

    test('flags arriving after Home appeared attach the host and the feed', () async {
      sync.start(); // Home appears: the server has not answered yet
      expect(host.isAttached, isFalse);
      expect(DriverCardsFeed.I.isAttached, isFalse);

      _server(_allOn); // the answer lands
      expect(host.isAttached, isTrue);
      expect(DriverCardsFeed.I.isAttached, isTrue);

      // The feed now reads on go-online.
      Get.find<AuthController>().isOnline.value = true;
      await Future<void>.delayed(Duration.zero);
      expect(cardReads, isNotEmpty);
    });

    test('drive report alone: the host attaches; voice arriving later re-wires it', () {
      sync.start();
      _server(const {'drive_report_enabled': true});
      expect(host.isAttached, isTrue);
      _server(const {
        'drive_report_enabled': true,
        'arsb_voice_checkin_enabled': true,
      });
      expect(host.isAttached, isTrue);
    });

    test('switched off at runtime: host + feed detach, the socket closes, polling stops',
        () async {
      sync.start();
      _server(_allOn);
      await ws.connectToRide('ride-1', 'tok');
      expect(ws.state.value, ArsbWsState.connected);
      final poll = reports.watchIfEnabled('ride-1');
      expect(poll, isNotNull);
      queue.submit(const ArsbCard(
        id: 'thrust-1',
        kind: ArsbCardKind.thrust,
        title: 'Thrust is up',
      ));
      expect(queue.front, isNotNull);

      _server(const {});
      await Future<void>.delayed(Duration.zero);

      expect(host.isAttached, isFalse);
      expect(DriverCardsFeed.I.isAttached, isFalse);
      expect(socket.closed, isTrue);
      expect(ws.state.value, ArsbWsState.idle);
      expect(poll!.isCancelled, isTrue);
      expect(queue.front, isNull);
    });

    test('a build-time flag is not detached when the server says off', () {
      FeatureFlags.arsbCardQueue = true;
      sync.start();
      expect(DriverCardsFeed.I.isAttached, isTrue);
      _server(_allOn);
      _server(const {});
      expect(DriverCardsFeed.I.isAttached, isTrue);
    });

    test('stop() stops following the server', () {
      sync.start();
      sync.stop();
      _server(_allOn);
      expect(host.isAttached, isFalse);
    });
  });

  group('voice still needs the driver\'s consent', () {
    test('the consent offer runs only once the server flag is on', () async {
      var prompts = 0;
      Future<void> prompt({bool Function()? isBusy}) async => prompts++;
      Future<void> offer() => VoiceConsentSheet.offerAfterHome(
            mounted: () => true,
            isBusy: () => false,
            delay: Duration.zero,
            prompt: prompt,
            askMic: ({bool Function()? isBusy}) async => false,
          );

      await offer();
      expect(prompts, 0);
      _server(const {'arsb_voice_checkin_enabled': true});
      await offer();
      expect(prompts, 1);
    });

    test('server flag on, no consent on record: the socket stays closed', () async {
      _server(const {'arsb_voice_checkin_enabled': true});
      final connector = FakeConnector([FakeArsbSocket()]);
      final ws = ArsbWsService.custom(
        connector: connector.call,
        timer: FakeTimers().create,
        consentGiven: () async => false,
        latestToken: () => 'tok',
        logger: (_) {},
      );
      await ws.connectToRide('ride-1', 'tok');
      expect(ws.state.value, ArsbWsState.awaitingConsent);
      expect(connector.uris, isEmpty);
      await ws.dispose();
    });
  });
}
