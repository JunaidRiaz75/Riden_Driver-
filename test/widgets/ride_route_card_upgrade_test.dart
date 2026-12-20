// The accepted-ride sheets (pickup and on-trip) share RideRouteCard: on a ride
// assigned as a class upgrade it carries "Upgrade · Rider booked …" above the
// fare; on every other ride it shows nothing new.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/models/booking_model.dart';

import '../support/arsb_test_app.dart';

Future<void> _pump(WidgetTester tester, BookingModel booking, {bool onTrip = false}) async {
  useSurface(tester);
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        SingleChildScrollView(
          child: RideRouteCard(booking: booking, onTrip: onTrip, accent: Colors.blue),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  arsbTestSetUp();

  final ride = <String, dynamic>{
    'id': '66f0c0ffee0000000000abcd',
    'status': 'driver_assigned',
    'currency': 'CAD',
    'pickup_address': '1 Main St',
    'dropoff_address': '2 Side St',
    'estimated_fare': 24.5,
    'vehicle_category': 'standard',
    'product_name': 'Riden Standard',
  };

  testWidgets('pickup sheet: an upgrade ride is labelled', (tester) async {
    await _pump(tester, BookingModel.fromJson({...ride, 'is_class_upgrade': true, 'matched_category': 'premium'}));
    expect(find.text('Upgrade · Rider booked Riden Standard'), findsOneWidget);
  });

  testWidgets('active ride: still labelled on the trip', (tester) async {
    await _pump(
      tester,
      BookingModel.fromJson({...ride, 'status': 'started', 'is_class_upgrade': true}),
      onTrip: true,
    );
    expect(find.text('Upgrade · Rider booked Riden Standard'), findsOneWidget);
  });

  testWidgets('no field (current prod) or not an upgrade: no label', (tester) async {
    await _pump(tester, BookingModel.fromJson(ride));
    expect(find.textContaining('Upgrade'), findsNothing);
    await _pump(tester, BookingModel.fromJson({...ride, 'is_class_upgrade': false}));
    expect(find.textContaining('Upgrade'), findsNothing);
  });
}
