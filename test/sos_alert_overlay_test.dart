import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/services/sos_alert_overlay.dart';

/// Regression: the passenger-SOS banner looked the overlay up with
/// `Overlay.maybeOf(Get.overlayContext!, rootOverlay: true)`, which returns null on
/// current Flutter — so a driver was never shown that their passenger had asked for help.
void main() {
  testWidgets('the passenger SOS banner appears over the app and can be cleared', (tester) async {
    await tester.pumpWidget(GetMaterialApp(home: const Scaffold(body: Text('home'))));
    expect(SosAlertOverlay.isShowing, isFalse);

    SosAlertOverlay.show(rideId: 'r1');
    await tester.pump();

    expect(SosAlertOverlay.isShowing, isTrue);
    expect(find.textContaining('Your passenger has requested assistance'), findsOneWidget);

    SosAlertOverlay.hide();
    await tester.pump();
    expect(SosAlertOverlay.isShowing, isFalse);
    expect(find.textContaining('Your passenger has requested assistance'), findsNothing);
  });
}
