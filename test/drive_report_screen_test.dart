// The post-drive report screen: waits for the report, shows the safety score,
// the four components, strengths and coaching, and handles every way the server
// can answer. The screen is flag-agnostic; whether a trip offers it is decided
// at its call sites (see drive_report_gate_test.dart).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/drive_report.dart';
import 'package:riden_driver_app/screens/drive_report/drive_report_screen.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';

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

/// Always cleans up what a test left on screen before the "no pending timers"
/// check runs.
void screenTest(String description, Future<void> Function(WidgetTester tester) body) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      Get.closeAllSnackbars();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
  });
}

// ─────────────────────────── drive-report plumbing ──────────────────────────

class ScriptedFetcher {
  ScriptedFetcher(this.script);
  final List<Object> script;
  int calls = 0;
  Completer<void>? gate;

  Future<DriveReportFetch> call(String rideId) async {
    calls++;
    final g = gate;
    if (g != null) await g.future;
    final next = script.length == 1 ? script.first : script.removeAt(0);
    if (next is DriveReportFetch) return next;
    throw next;
  }
}

const richReport = {
  'ready': true,
  'ride_id': 'r1',
  'safety_score': 87,
  'components': {
    'speed_compliance': 92,
    'smooth_driving': 81,
    'checkin_responsiveness': 100,
    'geofence_compliance': 76,
  },
  'strength': 'smooth_driving',
  'improvement': 'Keep a little more distance',
  'trend_vs_30d': 4,
  'coaching_suggestions': ['Brake earlier for red lights.', 'Ease off near the schoolyard.'],
  'summary': 'A calm, steady drive.',
  'stats': {'distance_km': 12.4, 'duration_min': 33, 'earnings_cad': 18.75, 'tip_cad': 3},
};

DriveReportFetch fetched(Map<String, dynamic> json) =>
    DriveReportFetched(DriveReport.fromJson(json));

void main() {
  tearDown(Get.reset);

  // ───────────────────────── drive report screen ────────────────────────────
  group('DriveReportScreen', () {
    late FakeTimers timers;
    late FakeClock clock;

    DriveReportService service(ScriptedFetcher f) {
      clock = FakeClock();
      timers = FakeTimers(clock: clock);
      return DriveReportService.custom(fetch: f.call, timer: timers.create, now: clock.call);
    }

    Future<void> open(WidgetTester tester, DriveReportService svc, {String rideId = 'r1'}) async {
      usePhone(tester);
      await tester.pumpWidget(app(Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => DriveReportScreen(rideId: rideId, service: svc),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> close(WidgetTester tester) async {
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    screenTest('shows the whole report: score, how they drove, coaching and trip numbers', (tester) async {
      final svc = service(ScriptedFetcher([fetched(richReport)]));
      await open(tester, svc);
      await tester.pump(const Duration(milliseconds: 1200)); // the donut fills in

      expect(find.text('Drive report'), findsOneWidget);
      expect(find.text('87'), findsOneWidget);
      expect(find.text('SAFETY SCORE'), findsOneWidget);
      expect(find.text('Great driving'), findsOneWidget);
      expect(find.text('4 points above your 30-day average'), findsOneWidget);
      expect(find.text('A calm, steady drive.'), findsOneWidget);

      expect(find.text('How you drove'), findsOneWidget);
      for (final label in ['Speed', 'Smooth driving', 'Check-ins', 'Safe zones']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Your strength'), findsOneWidget);
      expect(find.text('Next focus'), findsOneWidget);
      expect(find.text('Keep a little more distance'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Distance'), 400, scrollable: find.byType(Scrollable).first);
      expect(find.text('Coaching for next time'), findsOneWidget);
      expect(find.text('Brake earlier for red lights.'), findsOneWidget);
      expect(find.text('Ease off near the schoolyard.'), findsOneWidget);
      expect(find.text('12.4 km'), findsOneWidget);
      expect(find.text('33 min'), findsOneWidget);
      expect(find.text('\$18.75'), findsOneWidget);
      expect(find.text('\$3.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    screenTest('waits calmly while the report is being made, then shows it', (tester) async {
      final f = ScriptedFetcher([
        const DriveReportFetched(DriveReport(ready: false, rideId: 'r1', retryAfterS: 20)),
        fetched(richReport),
      ]);
      final svc = service(f);
      await open(tester, svc);

      expect(find.text('Preparing your drive report…'), findsOneWidget);
      expect(find.text('It usually takes a couple of minutes after a trip.'), findsOneWidget);
      expect(find.text('SAFETY SCORE'), findsNothing);

      timers.fireFirst(); // the retry_after_s wait elapses
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 1200));

      expect(find.text('Preparing your drive report…'), findsNothing);
      expect(find.text('87'), findsOneWidget);
      expect(f.calls, 2);
      await close(tester);
    });

    screenTest('a trip with no score still shows the rest, without alarm', (tester) async {
      final svc = service(ScriptedFetcher([
        fetched({
          'ready': true,
          'ride_id': 'r1',
          'safety_score': null,
          'summary': 'A short trip.',
          'stats': {'distance_km': 2.0, 'duration_min': 8},
        }),
      ]));
      await open(tester, svc);
      await tester.pump(const Duration(milliseconds: 1200));

      expect(find.text('—'), findsWidgets);
      expect(find.text('Thanks for driving safely'), findsOneWidget);
      expect(find.text('A short trip.'), findsOneWidget);
      expect(find.textContaining('enough driving data'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    screenTest('a low score is "room to grow", with no negative wording', (tester) async {
      final svc = service(ScriptedFetcher([
        fetched({...richReport, 'safety_score': 41, 'trend_vs_30d': -6}),
      ]));
      await open(tester, svc);
      await tester.pump(const Duration(milliseconds: 1200));

      expect(find.text('Room to grow'), findsOneWidget);
      expect(find.text('6 points to go to match your 30-day average'), findsOneWidget);
      for (final bad in ['Poor', 'Bad', 'Unsafe', 'Dangerous', 'Failed', 'Warning']) {
        expect(find.textContaining(bad), findsNothing, reason: bad);
      }
      await close(tester);
    });

    screenTest('never ready: a quiet "not ready yet", with a way to check again', (tester) async {
      final f = ScriptedFetcher([const DriveReportFetched(DriveReport(ready: false, rideId: 'r1', retryAfterS: 60))]);
      final svc = service(f);
      await open(tester, svc);
      while (timers.active.isNotEmpty) {
        timers.fireFirst();
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Your report isn\'t ready yet'), findsOneWidget);
      expect(find.textContaining('trip\'s details'), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);
      expect(f.calls, 8, reason: 'about seven minutes of polling, then it stops');

      // Checking again starts a fresh wait.
      await tester.tap(find.text('Check again'));
      await tester.pump();
      expect(find.text('Preparing your drive report…'), findsOneWidget);
      expect(f.calls, 9);
      await close(tester);
    });

    screenTest('no report for this trip is said plainly, without alarm', (tester) async {
      final svc = service(ScriptedFetcher([const DriveReportMissing()]));
      await open(tester, svc);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('No report for this trip'), findsOneWidget);
      expect(find.text('Check again'), findsNothing);
      await close(tester);
    });

    screenTest('leaving the screen stops the polling', (tester) async {
      final f = ScriptedFetcher([const DriveReportFetched(DriveReport(ready: false, rideId: 'r1', retryAfterS: 20))]);
      final svc = service(f);
      await open(tester, svc);
      final waiting = timers.active.single;

      await close(tester);

      expect(waiting.cancelled, isTrue, reason: 'the wait was cancelled when the screen closed');
      expect(timers.active, isEmpty);
      expect(f.calls, 1);
    });

    screenTest('leaving while a request is in flight ignores its late answer', (tester) async {
      final gate = Completer<void>();
      final f = ScriptedFetcher([fetched(richReport)])..gate = gate;
      final svc = service(f);
      await open(tester, svc);
      await close(tester);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(svc.cached('r1'), isNull);
    });

    screenTest('a report that is already cached shows at once, without waiting', (tester) async {
      final f = ScriptedFetcher([fetched(richReport)]);
      final svc = service(f);
      await svc.poll('r1').result; // fetched earlier (e.g. by the background watch)
      expect(f.calls, 1);

      await open(tester, svc);
      expect(find.text('Preparing your drive report…'), findsNothing);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.text('87'), findsOneWidget);
      expect(f.calls, 1, reason: 'no second request');
      await close(tester);
    });

    screenTest('renders in the light theme and on a small phone', (tester) async {
      final svc = service(ScriptedFetcher([fetched(richReport)]));
      usePhone(tester, w: 320, h: 568, dpr: 2);
      await tester.pumpWidget(app(
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => DriveReportScreen(rideId: 'r1', service: svc),
              )),
              child: const Text('open'),
            ),
          ),
        ),
        theme: ThemeData.light(),
      ));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 1200));
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  });
}
