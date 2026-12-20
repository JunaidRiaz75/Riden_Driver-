// CarPlay / Android Auto "Emergency — alert Riden": the row the car shows for
// each SOS state, and what a tap does (silent countdown, tap again cancels,
// no-op once Riden has it).

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/car_bridge.dart';
import 'package:riden_driver_app/services/driver_sos.dart';

import 'support/fake_timers.dart';
import 'support/sos_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('car SOS row', () {
    test('idle: the emergency item, silent', () {
      final row = CarBridgeService.carSosRow(phase: SosPhase.idle);
      expect(row['sosTitle'], 'Emergency — alert Riden');
      expect(row['sosDetail'], contains('No call is placed'));
      expect(row['sosActive'], isFalse);
    });

    test('countdown, sending, alerted, acknowledged, failed, closed', () {
      expect(CarBridgeService.carSosRow(phase: SosPhase.countdown, countdownLeft: 2)['sosTitle'],
          'Alerting Riden in 2…');
      expect(CarBridgeService.carSosRow(phase: SosPhase.countdown)['sosDetail'], 'Tap again to cancel');
      expect(CarBridgeService.carSosRow(phase: SosPhase.sending)['sosTitle'], 'Emergency — Sending…');
      expect(CarBridgeService.carSosRow(phase: SosPhase.alerted)['sosTitle'], 'Riden alerted');
      expect(CarBridgeService.carSosRow(phase: SosPhase.legacyAlerted)['sosTitle'], 'Riden alerted');
      final ack = CarBridgeService.carSosRow(phase: SosPhase.acknowledged);
      expect(ack['sosTitle'], 'Riden alerted');
      expect(ack['sosDetail'], 'A Riden safety agent is on it');
      expect(ack['sosActive'], isTrue);
      expect(CarBridgeService.carSosRow(phase: SosPhase.retrying)['sosTitle'],
          'Emergency — Not sent, retrying');
      final closed = CarBridgeService.carSosRow(
          phase: SosPhase.closed, closedMessage: 'Closed by Riden safety team');
      expect(closed['sosTitle'], 'Emergency — alert Riden');
      expect(closed['sosDetail'], 'Closed by Riden safety team');
      expect(closed['sosActive'], isFalse);
    });
  });

  group('car tap', () {
    late FakeSosServer server;
    late FakeTimers timers;
    late DriverSos sos;
    late List<String> dialed;

    setUp(() {
      final clock = FakeClock(DateTime.utc(2026, 10, 9, 18));
      timers = FakeTimers(clock: clock);
      server = FakeSosServer(clock);
      dialed = [];
      sos = fakeSos(server, timers, dialed: dialed);
    });

    tearDown(() => sos.endSession());

    test('starts a silent countdown with the car source; a second tap cancels', () {
      CarBridgeService.onCarSos(sos, source: SosSource.androidAuto);
      expect(sos.phase, SosPhase.countdown);
      expect(sos.source, SosSource.androidAuto);
      expect(sos.call911, isFalse);
      sos.chooseCall911(true);
      expect(sos.call911, isFalse, reason: 'nothing dials from the car');

      CarBridgeService.onCarSos(sos, source: SosSource.androidAuto);
      expect(sos.phase, SosPhase.idle);
    });

    test('sends with source carplay, never dials; later taps do nothing', () async {
      server.acceptAlerts();
      CarBridgeService.onCarSos(sos, source: SosSource.carplay);
      for (var i = 0; i < DriverSos.countdownSeconds; i++) {
        timers.fireDelay(const Duration(seconds: 1));
      }
      await pumpEventQueue();
      expect(sos.phase, SosPhase.alerted);
      expect(server.posted.single.$2['source'], 'carplay');
      expect(timers.fireDelay(DriverSos.dialCap), isFalse);
      expect(dialed, isEmpty);

      CarBridgeService.onCarSos(sos, source: SosSource.carplay);
      expect(sos.phase, SosPhase.alerted);
      expect(server.calls.where((c) => c.endsWith('/driver/sos')), hasLength(1));
    });
  });
}
