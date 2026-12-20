import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/widgets/safety_confirmation_dialog.dart';

void main() {
  testWidgets('shows the SOS confirmation copy and forwards button taps', (
    tester,
  ) async {
    var callOrShareTrips = 0;
    var requestsForHelp = 0;
    var cancellations = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SafetyConfirmationDialog(
            onCallOrShareTrip: () => callOrShareTrips++,
            onGetHelp: () => requestsForHelp++,
            onCancel: () => cancellations++,
          ),
        ),
      ),
    );

    expect(find.text('Are you in danger?'), findsOneWidget);
    expect(find.textContaining('local emergency number'), findsOneWidget);
    expect(find.text('Call / share trip'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Yes, get help'), findsOneWidget);

    await tester.tap(find.text('Call / share trip'));
    await tester.tap(find.text('Cancel'));
    await tester.tap(find.text('Yes, get help'));

    expect(callOrShareTrips, 1);
    expect(cancellations, 1);
    expect(requestsForHelp, 1);
  });
}
