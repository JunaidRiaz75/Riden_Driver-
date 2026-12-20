// P1-04 / P3-2 / P3-4 companions: the pure decisions behind the fixes.
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/home/home.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';
import 'package:riden_driver_app/widgets/state_overlays.dart';

void main() {
  group('P1-04 isTransientAcceptRefusal', () {
    test('backend transient 409 texts do not decline', () {
      expect(isTransientAcceptRefusal(
          'This ride is being offered to another driver right now.'), isTrue);
      expect(isTransientAcceptRefusal(
          "This ride's payment isn't authorized yet — it can't be accepted."),
          isTrue);
      expect(isTransientAcceptRefusal(
          'Finish or cancel your current ride before accepting another.'),
          isTrue);
    });
    test('permanent refusals still decline', () {
      expect(isTransientAcceptRefusal('Ride already accepted'), isFalse);
      expect(isTransientAcceptRefusal(
          "Your vehicle doesn't match the category requested for this ride."),
          isFalse);
    });
  });

  group('P3-2 resumeRefusalAction', () {
    test('a coded server refusal goes offline at once', () {
      const r = GoOnlineRefusal('Rest required',
          code: GoOnlineRefusal.hosRestRequired);
      expect(resumeRefusalAction(r, 0), ResumeRefusalAction.refuse);
    });
    test('network / 5xx (no code) retries, then gives up', () {
      const r = GoOnlineRefusal("Couldn't reach the server");
      for (var i = 0; i < resumeRetryDelays.length; i++) {
        expect(resumeRefusalAction(r, i), ResumeRefusalAction.retry);
      }
      expect(resumeRefusalAction(r, resumeRetryDelays.length),
          ResumeRefusalAction.giveUp);
    });
  });

  testWidgets('P3-4 Go Online ignores taps while an attempt is in flight',
      (tester) async {
    Get.testMode = true;
    var taps = 0;
    Future<void> pump(bool busy) => tester.pumpWidget(ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => MaterialApp(
            home: Scaffold(
              body: OfflineOverlay(
                name: 'D',
                onGoOnline: () => taps++,
                onHome: () {},
                onMenu: () {},
                isGoingOnline: busy,
              ),
            ),
          ),
        ));
    await pump(true);
    await tester.tap(find.byType(OfflineOverlay), warnIfMissed: false);
    final button = find.text('Go Online');
    if (button.evaluate().isNotEmpty) await tester.tap(button);
    await tester.pump();
    expect(taps, 0);
    await pump(false);
    await tester.tap(find.text('Go Online'));
    await tester.pump();
    expect(taps, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
    Get.reset();
  });
}
