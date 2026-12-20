// The overlay host ships dark (FeatureFlags.arsbVoiceCheckin). Attaching it
// applies the ARSB audio context to every audioplayers player in the app (the
// ride-request sound, the chimes) and subscribes to the check-in socket, so a
// plain build must never reach it: HomeScreen calls attachIfEnabled().


import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/widgets/arsb_overlay_host.dart';

import 'support/fake_arsb_socket.dart';
import 'support/fake_timers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ArsbWsService ws;
  late ArsbOverlayHost host;

  setUp(() {
    ws = ArsbWsService.custom(
      connector: FakeConnector([FakeArsbSocket()]).call,
      timer: FakeTimers().create,
      consentGiven: () async => true,
      latestToken: () => 'tok',
      logger: (_) {},
    );
    host = ArsbOverlayHost.custom(ws: ws);
  });

  tearDown(() async {
    host.detach();
    await ws.dispose();
    FeatureFlags.resetForTests();
  });

  test('flag off (the default): HomeScreen\'s attach does nothing', () {
    host.attachIfEnabled();
    expect(host.isAttached, isFalse);
    host.attachIfEnabled();
    expect(host.isAttached, isFalse);
  });

  test('flag on: it attaches, and only once', () {
    FeatureFlags.arsbVoiceCheckin = true;
    host.attachIfEnabled();
    expect(host.isAttached, isTrue);
    host.attachIfEnabled();
    expect(host.isAttached, isTrue);
  });

  test('turning the flag off later does not detach, and attach() itself stays flag-agnostic', () {
    host.attach();
    expect(host.isAttached, isTrue);
    FeatureFlags.arsbVoiceCheckin = false;
    expect(host.isAttached, isTrue);
  });
}
