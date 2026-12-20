import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/arsb_session.dart';
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';

import 'support/fake_arsb_socket.dart';
import 'support/fake_timers.dart';

void main() {
  test('end() tears down a channel that a late booking poll re-opened (the logout race)', () async {
    final first = FakeArsbSocket();
    final second = FakeArsbSocket();
    final connector = FakeConnector([first, second]);
    final ws = ArsbWsService.custom(
      connector: connector.call,
      timer: FakeTimers().create,
      consentGiven: () async => true,
      latestToken: () => 'tok',
      logger: (_) {},
    );
    final consent = ArsbVoiceConsentService.custom(transport: (m, u, {body}) async => throw StateError('offline'));
    final reports = DriveReportService.custom(
      fetch: (_) async => const DriveReportFetchFailed(),
      timer: FakeTimers().create,
    );

    await ws.connectToRide('r1', 'jwt');
    ArsbSession.end(ws: ws, consent: consent, reports: reports); // logout begins
    await pumpEventQueue();
    expect(ws.state.value, ArsbWsState.idle);

    // ...the logout request is still in flight and a poll reconnects:
    await ws.connectToRide('r1', 'jwt');
    expect(ws.state.value, ArsbWsState.connected, reason: 'the race');

    // The token has now cleared: the second end() closes it for good.
    ArsbSession.end(ws: ws, consent: consent, reports: reports);
    await pumpEventQueue();
    expect(ws.state.value, ArsbWsState.idle);
    expect(ws.activeRideId.value, isNull);
    expect(second.closed, isTrue);
    await ws.dispose();
  });

  test('end() is safe to call any number of times', () {
    expect(ArsbSession.end, returnsNormally);
    expect(ArsbSession.end, returnsNormally);
  });

  test('logout ends the voice session again AFTER the token is cleared, and once more at the end', () {
    final src = File('lib/controllers/auth_controller.dart').readAsStringSync();
    final logout = src.substring(src.indexOf('Future<void> logout('));
    final tokenCleared = logout.indexOf("token.value = '';");
    final ends = RegExp(r'ArsbSession\.end\(\)').allMatches(logout).map((m) => m.start).toList();
    expect(tokenCleared, greaterThan(0));
    expect(ends.length, greaterThanOrEqualTo(3), reason: 'up front, after the token clears, and in finally');
    expect(ends.where((i) => i > tokenCleared), isNotEmpty);
    expect(logout.indexOf('finally {'), greaterThan(0));
    expect(ends.last, greaterThan(logout.indexOf('finally {')));
  });
}
