// A report that becomes ready while the driver is doing something else shows a
// quiet banner with a way in (never a screen that takes over), via the overlay
// host. The host is flag-agnostic here (attach()); drive_report_gate_test.dart
// covers when HomeScreen attaches it.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/drive_report.dart';
import 'package:riden_driver_app/screens/drive_report/drive_report_screen.dart';
import 'package:riden_driver_app/services/arsb_ws_service.dart';
import 'package:riden_driver_app/services/drive_report_service.dart';
import 'package:riden_driver_app/widgets/arsb_overlay_host.dart';
import 'package:riden_driver_app/widgets/arsb_top_layer.dart';

import 'support/fake_arsb_socket.dart';
import 'support/fake_timers.dart';

void main() {
  tearDown(() {
    ArsbTopLayer.hideAll();
    Get.reset();
  });

  testWidgets('a ready drive report shows a quiet banner that opens the report', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final timers = FakeTimers(clock: FakeClock());
    final ws = ArsbWsService.custom(
      connector: FakeConnector([FakeArsbSocket()]).call,
      timer: timers.create,
      consentGiven: () async => true,
      latestToken: () => 'tok',
      logger: (_) {},
    );
    final ready = DriveReport(ready: true, rideId: 'r1', safetyScore: 82);
    final reports = DriveReportService.custom(
      fetch: (_) async => DriveReportFetched(ready),
      timer: timers.create,
    );
    final host = ArsbOverlayHost.custom(ws: ws, reports: reports)..attach();

    try {
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => GetMaterialApp(
          theme: ThemeData.dark(),
          home: const Scaffold(body: Center(child: Text('map'))),
        ),
      ));
      // Announce as the background watch would.
      reports.watch('r1');
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Your drive report is ready'), findsOneWidget);
      expect(find.text('Safety score 82 — tap to see how that trip went.'), findsOneWidget);
      expect(find.byType(DriveReportScreen), findsNothing, reason: 'never takes over the screen');

      await tester.tap(find.text('Your drive report is ready'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(DriveReportScreen), findsOneWidget);
      expect(find.text('Your drive report is ready'), findsNothing, reason: 'the banner got out of the way');

      // Leave the screen (cancels its polling).
      Get.key.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    } finally {
      host.detach();
      await reports.dispose();
      await ws.dispose();
      ArsbTopLayer.hideAll();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
