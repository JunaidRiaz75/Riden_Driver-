// The driver SOS screens: the 3 s countdown (Cancel, call / silent choice),
// the active SOS screen in each state, minimise / reopen, the shield button,
// and both screens on a small phone at the app's largest text size.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/client_config.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/sos/driver_sos_layer.dart';
import 'package:riden_driver_app/widgets/sos/sos_button.dart';

import '../support/arsb_test_app.dart';
import '../support/fake_timers.dart';
import '../support/sos_fakes.dart';

void main() {
  arsbTestSetUp();

  late FakeClock clock;
  late FakeTimers timers;
  late FakeSosServer server;
  late DriverSos sos;
  late List<String> dialed;

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 10, 9, 18));
    timers = FakeTimers(clock: clock);
    server = FakeSosServer(clock);
    dialed = [];
    sos = fakeSos(server, timers, dialed: dialed);
  });

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> mount(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1.0,
  }) async {
    useSurface(tester, size: size);
    await tester.pumpWidget(
      arsbTestApp(
        DriverSosLayer(sos: sos, child: const SizedBox.expand()),
        dark: true,
        size: size,
        textScale: textScale,
        scaffold: false,
      ),
    );
  }

  Future<void> runCountdown(WidgetTester tester) async {
    for (var i = 0; i < DriverSos.countdownSeconds; i++) {
      timers.fireDelay(const Duration(seconds: 1));
      await flush(tester);
    }
  }

  group('countdown', () {
    testWidgets(
      'shows the seconds, defaults to "+ call 911", Cancel sends nothing',
      (tester) async {
        await mount(tester);
        sos.begin(source: SosSource.appButton);
        await flush(tester);

        expect(find.text('Alerting Riden in 3'), findsOneWidget);
        expect(find.text('Alert Riden + call 911'), findsOneWidget);
        expect(find.text('Alert Riden only (silent)'), findsOneWidget);
        expect(sos.call911, isTrue);

        await tester.tap(find.byKey(const ValueKey('sos-choice-silent')));
        await flush(tester);
        expect(sos.call911, isFalse);

        timers.fireDelay(const Duration(seconds: 1));
        await flush(tester);
        expect(find.text('Alerting Riden in 2'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('sos-countdown-cancel')));
        await flush(tester);
        expect(sos.phase, SosPhase.idle);
        expect(find.byKey(const ValueKey('sos-countdown-title')), findsNothing);
        expect(server.calls, isEmpty);
      },
    );

    testWidgets('from the car: silent only, no call choice', (tester) async {
      await mount(tester);
      sos.begin(source: SosSource.carplay);
      await flush(tester);
      expect(find.byKey(const ValueKey('sos-choice-call')), findsNothing);
      expect(sos.call911, isFalse);
      expect(find.textContaining('Silent alert from your car'), findsOneWidget);
      sos.cancelCountdown();
      await flush(tester);
    });
  });

  group('active screen', () {
    testWidgets(
      'alerted: status, Call 911, the false-alarm countdown; no I\'m safe',
      (tester) async {
        server.acceptAlerts();
        await mount(tester);
        sos.begin(source: SosSource.appButton);
        sos.chooseCall911(false);
        await flush(tester);
        await runCountdown(tester);

        expect(find.text('Riden safety team alerted'), findsOneWidget);
        expect(find.byKey(const ValueKey('sos-call-911')), findsOneWidget);
        // The window was opened before the 3 s countdown ran on the fake clock.
        expect(find.text('Cancel — false alarm (57s)'), findsOneWidget);
        expect(find.byKey(const ValueKey('sos-safe')), findsNothing);
        expect(
          find.byKey(const ValueKey('sos-call-support')),
          findsNothing,
          reason: 'no support number is configured in this build',
        );

        await tester.tap(find.byKey(const ValueKey('sos-call-911')));
        await flush(tester);
        expect(dialed, ['911']);
        sos.endSession();
        await flush(tester);
      },
    );

    testWidgets('after the window: I\'m safe with the explanation; tapping it '
        'tells Riden', (tester) async {
      server.acceptAlerts();
      server
          .routes['POST ${FakeSosServer.path(ApiConstants.driverSosCancelEndpoint('inc-1'))}'] = (
        409,
        {
          'detail': {'code': 'SOS_CANCEL_WINDOW_PASSED', 'message': 'Too late'},
        },
      );
      server.routes['POST ${FakeSosServer.path(ApiConstants.driverSosSafeEndpoint('inc-1'))}'] =
          (
            200,
            {
              ...server.incident(canCancel: false),
              'reporter_marked_safe_at': '2026-10-09T18:02:00Z',
            },
          );
      await mount(tester);
      sos.begin(source: SosSource.appButton);
      sos.chooseCall911(false);
      await flush(tester);
      await runCountdown(tester);

      await tester.tap(find.byKey(const ValueKey('sos-cancel')));
      await flush(tester);
      expect(find.byKey(const ValueKey('sos-cancel')), findsNothing);
      expect(find.byKey(const ValueKey('sos-safe')), findsOneWidget);
      expect(find.text(DriverSos.safeCopy), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sos-safe')));
      await flush(tester);
      expect(
        server.calls,
        contains(
          'POST ${FakeSosServer.path(ApiConstants.driverSosSafeEndpoint('inc-1'))}',
        ),
      );
      expect(find.byKey(const ValueKey('sos-safe')), findsNothing);
      expect(find.byKey(const ValueKey('sos-notice')), findsOneWidget);
      sos.endSession();
      await flush(tester);
    });

    testWidgets(
      'when the window runs out on screen, Cancel gives way to I\'m safe',
      (tester) async {
        server.acceptAlerts();
        await mount(tester);
        sos.begin(source: SosSource.appButton);
        sos.chooseCall911(false);
        await flush(tester);
        await runCountdown(tester);
        expect(find.byKey(const ValueKey('sos-cancel')), findsOneWidget);

        clock.advance(const Duration(seconds: 58));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byKey(const ValueKey('sos-cancel')), findsNothing);
        expect(find.byKey(const ValueKey('sos-safe')), findsOneWidget);
        sos.endSession();
        await flush(tester);
      },
    );

    testWidgets('acknowledged: "A Riden safety agent is on it"', (
      tester,
    ) async {
      server.acceptAlerts(acknowledged: true, canCancel: false);
      await mount(tester);
      sos.begin(source: SosSource.appButton);
      sos.chooseCall911(false);
      await flush(tester);
      await runCountdown(tester);
      expect(find.text('A Riden safety agent is on it'), findsOneWidget);
      sos.endSession();
      await flush(tester);
    });

    testWidgets('not sent: the status is red and Cancel still stops it', (
      tester,
    ) async {
      server.routes['POST ${FakeSosServer.path(ApiConstants.driverSosEndpoint)}'] =
          (503, {'detail': 'busy'});
      await mount(tester);
      sos.begin(source: SosSource.appButton);
      sos.chooseCall911(false);
      await flush(tester);
      await runCountdown(tester);

      final status = tester.widget<Text>(
        find.byKey(const ValueKey('sos-status')),
      );
      expect(status.data, 'Not sent — retrying');
      expect(status.style?.color, RidenColors.brandRed);
      await tester.tap(find.byKey(const ValueKey('sos-cancel')));
      await flush(tester);
      expect(sos.phase, SosPhase.idle);
    });

    testWidgets('older server: Riden alerted + Call 911 + Close only', (
      tester,
    ) async {
      server.routes['POST ${FakeSosServer.path(ApiConstants.sosReportEndpoint)}'] =
          (200, {'success': true});
      await mount(tester);
      sos.begin(source: SosSource.appButton);
      sos.chooseCall911(false);
      await flush(tester);
      await runCountdown(tester);

      expect(find.text('Riden safety team alerted'), findsOneWidget);
      expect(find.byKey(const ValueKey('sos-call-911')), findsOneWidget);
      expect(find.byKey(const ValueKey('sos-cancel')), findsNothing);
      expect(find.byKey(const ValueKey('sos-safe')), findsNothing);
      expect(find.byKey(const ValueKey('sos-minimise')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sos-close')));
      await flush(tester);
      expect(sos.phase, SosPhase.idle);
    });

    testWidgets('Call Riden support appears when a number is configured', (
      tester,
    ) async {
      server.acceptAlerts();
      useSurface(tester);
      await tester.pumpWidget(
        arsbTestApp(
          SosActiveView(sos: sos, supportPhone: '+18005550100'),
          dark: true,
          scaffold: false,
        ),
      );
      sos.begin(source: SosSource.appButton);
      sos.chooseCall911(false);
      await runCountdown(tester);
      await flush(tester);
      expect(find.byKey(const ValueKey('sos-call-support')), findsOneWidget);
      sos.endSession();
      await flush(tester);
    });

    testWidgets(
      'Call Riden support appears from the server when the build has none',
      (tester) async {
        ClientConfigService.I.resetForTests();
        ClientConfigService.fetcher = () async => {'support_phone': '+16045550100'};
        addTearDown(ClientConfigService.I.resetForTests);
        server.acceptAlerts();
        useSurface(tester);
        await tester.pumpWidget(
          arsbTestApp(SosActiveView(sos: sos), dark: true, scaffold: false),
        );
        sos.begin(source: SosSource.appButton);
        sos.chooseCall911(false);
        await runCountdown(tester);
        await flush(tester);
        expect(find.byKey(const ValueKey('sos-call-support')), findsOneWidget);
        sos.endSession();
        await flush(tester);
      },
    );

    testWidgets('a configured number means the server is not even asked', (
      tester,
    ) async {
      ClientConfigService.I.resetForTests();
      var asked = 0;
      ClientConfigService.fetcher = () async {
        asked++;
        return {'support_phone': '+16045550100'};
      };
      addTearDown(ClientConfigService.I.resetForTests);
      server.acceptAlerts();
      useSurface(tester);
      await tester.pumpWidget(
        arsbTestApp(
          SosActiveView(sos: sos, supportPhone: '+18005550100'),
          dark: true,
          scaffold: false,
        ),
      );
      await flush(tester);
      expect(asked, 0);
    });

    testWidgets('Minimise leaves a red strip; tapping it reopens the screen', (
      tester,
    ) async {
      server.acceptAlerts();
      await mount(tester);
      sos.begin(source: SosSource.appButton);
      sos.chooseCall911(false);
      await flush(tester);
      await runCountdown(tester);

      await tester.tap(find.byKey(const ValueKey('sos-minimise')));
      await flush(tester);
      expect(find.byKey(const ValueKey('sos-status')), findsNothing);
      expect(find.text('SOS · Riden safety team alerted'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sos-pill')));
      await flush(tester);
      expect(find.byKey(const ValueKey('sos-status')), findsOneWidget);
      sos.endSession();
      await flush(tester);
    });

    testWidgets('closed by Riden: the message, then it goes away', (
      tester,
    ) async {
      server.acceptAlerts();
      server.routes['GET ${FakeSosServer.path(ApiConstants.driverSosActiveEndpoint)}'] =
          (200, {'incident': null});
      await mount(tester);
      sos.begin(source: SosSource.appButton);
      sos.chooseCall911(false);
      await flush(tester);
      await runCountdown(tester);

      timers.fireDelay(DriverSos.pollEvery);
      await flush(tester);
      expect(find.text('Closed by Riden safety team'), findsOneWidget);
      expect(find.byKey(const ValueKey('sos-call-911')), findsNothing);
      timers.fireDelay(DriverSos.closeAfter);
      await flush(tester);
      expect(find.text('Closed by Riden safety team'), findsNothing);
    });
  });

  group('small phone, largest text', () {
    for (final state in ['countdown', 'active', 'safe']) {
      testWidgets('$state fits 320x568 at 1.2x text', (tester) async {
        server.acceptAlerts(canCancel: state != 'safe');
        await mount(tester, size: const Size(320, 568), textScale: 1.2);
        sos.begin(source: SosSource.appButton);
        await flush(tester);
        if (state != 'countdown') {
          sos.chooseCall911(false);
          await runCountdown(tester);
        }
        expect(tester.takeException(), isNull);
        if (state == 'countdown') {
          expect(
            find.byKey(const ValueKey('sos-countdown-cancel')),
            findsOneWidget,
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('sos-countdown-cancel')),
          );
        } else {
          expect(find.byKey(const ValueKey('sos-call-911')), findsOneWidget);
        }
        sos.endSession();
        await flush(tester);
      });
    }
  });

  group('SOS button', () {
    testWidgets('shows the white shield icon and SOS label', (tester) async {
      await tester.pumpWidget(arsbTestApp(SosButton(onPressed: () {})));
      final icon = tester.widget<Icon>(find.byIcon(Icons.shield_rounded));
      expect(icon.color, Colors.white);
      expect(find.text('SOS'), findsOneWidget);
    });

    testWidgets('a tap opens the countdown', (tester) async {
      var pressed = 0;
      await tester.pumpWidget(
        arsbTestApp(SosButton(onPressed: () => pressed++)),
      );
      await tester.tap(find.byType(SosButton));
      await tester.pump();
      expect(pressed, 1);
    });

    testWidgets('so does a 1 s press', (tester) async {
      var pressed = 0;
      await tester.pumpWidget(
        arsbTestApp(SosButton(onPressed: () => pressed++)),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(SosButton)),
      );
      await tester.pump(const Duration(milliseconds: 1100));
      await gesture.up();
      await tester.pump();
      expect(pressed, 1);
    });

    testWidgets('is at least the default 30 x 30', (tester) async {
      await tester.pumpWidget(arsbTestApp(SosButton(onPressed: () {})));
      final size = tester.getSize(find.byKey(const ValueKey('sos-button')));
      expect(size.width, greaterThanOrEqualTo(30));
      expect(size.height, greaterThanOrEqualTo(30));
    });
  });
}
