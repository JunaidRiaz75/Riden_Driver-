import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/widgets/safety_check_sheet.dart';

void main() {
  testWidgets('shows safety actions and forwards each button tap', (
    tester,
  ) async {
    var emergencyCalls = 0;
    var shares = 0;
    var cancellations = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SafetyCheckSheet(
            onCallEmergency: () => emergencyCalls++,
            onShareRideDetails: () => shares++,
            onCancel: () => cancellations++,
          ),
        ),
      ),
    );

    expect(find.text('Are You Safe?'), findsOneWidget);
    expect(find.text('Call Emergency'), findsOneWidget);
    expect(find.text('Share Ride Details'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);

    await tester.tap(find.text('Call Emergency'));
    await tester.tap(find.text('Share Ride Details'));
    await tester.tap(find.text('Cancel'));

    expect(emergencyCalls, 1);
    expect(shares, 1);
    expect(cancellations, 1);
  });
}
