// `sos_followup` push (the safety team acted on the driver's own SOS): an
// open SOS screen refreshes from the server; with none open, a short notice.

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/services/notification_router.dart';

import 'support/fake_timers.dart';
import 'support/sos_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSosServer server;
  late FakeTimers timers;
  late DriverSos sos;
  late List<String> notices;
  final activeCall = 'GET ${FakeSosServer.path(ApiConstants.driverSosActiveEndpoint)}';

  setUp(() {
    final clock = FakeClock(DateTime.utc(2026, 10, 9, 18));
    timers = FakeTimers(clock: clock);
    server = FakeSosServer(clock);
    sos = fakeSos(server, timers);
    DriverSos.instance = sos;
    notices = [];
    NotificationRouter.sosFollowupNotice = (title, message) => notices.add('$title|$message');
  });

  tearDown(() {
    sos.endSession();
    DriverSos.instance = null;
    NotificationRouter.sosFollowupNotice = (_, _) {};
  });

  Future<void> alerted() async {
    server.acceptAlerts();
    sos.begin(source: SosSource.appButton, silent: true);
    for (var i = 0; i < DriverSos.countdownSeconds; i++) {
      timers.fireDelay(const Duration(seconds: 1));
    }
    await pumpEventQueue();
    expect(sos.phase, SosPhase.alerted);
  }

  test('recognised by type', () {
    expect(NotificationRouter.isSosFollowup({'type': 'sos_followup'}), isTrue);
    expect(NotificationRouter.isSosFollowup({'type': 'passenger_sos_driver_alert'}), isFalse);
  });

  test('with the SOS screen open it refreshes the incident (no notice)', () async {
    await alerted();
    server.routes[activeCall] = (200, {'incident': server.incident(acknowledged: true)});
    final handled = NotificationRouter.handle(const RemoteMessage(
      data: {'type': 'sos_followup', 'incident_id': 'inc-1'},
    ));
    await pumpEventQueue();
    expect(handled, isTrue);
    expect(server.calls, contains(activeCall));
    expect(sos.phase, SosPhase.acknowledged);
    expect(notices, isEmpty);
  });

  test('with no screen: "Riden safety followed up", with the push text', () async {
    server.routes[activeCall] = (200, {'incident': null});
    final handled = NotificationRouter.handle(const RemoteMessage(
      data: {'type': 'sos_followup', 'incident_id': 'inc-1'},
      notification: RemoteNotification(
        title: 'Riden safety',
        body: 'A Riden team member is following up on your alert.',
      ),
    ));
    await pumpEventQueue();
    expect(handled, isTrue);
    expect(notices, ['Riden safety followed up|A Riden team member is following up on your alert.']);
    // It also checks for an incident still open (e.g. reopened by Riden).
    expect(server.calls, contains(activeCall));
    expect(sos.phase, SosPhase.idle);
  });

  test('a tap in the bell goes the same way', () async {
    server.routes[activeCall] = (200, {'incident': null});
    expect(NotificationRouter.openFromData({'type': 'sos_followup'}), isTrue);
    await pumpEventQueue();
    expect(notices.single, startsWith('Riden safety followed up|'));
  });
}
