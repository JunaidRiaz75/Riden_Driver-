// P6-01: the backend never sends req_vehicle/main_category, so
// BookingModel.mainCategory is always the fabricated 'Standard' and the
// ride route card shows a "Standard" class chip on a handicap/SUV ride.
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/models/booking_model.dart';

import '../support/arsb_test_app.dart';

void main() {
  arsbTestSetUp();

  // Shape of DriverRideResponse (app/schemas/driver_ride.py) for a handicap ride.
  final ride = BookingModel.fromJson({
    'id': '66f0c0ffee0000000000abcd',
    'status': 'driver_assigned',
    'currency': 'CAD',
    'pickup_address': '1 Main St',
    'dropoff_address': '2 Side St',
    'estimated_distance_km': 5.0,
    'estimated_duration_min': 12.0,
    'vehicle_category': 'handicap',
    'product_name': 'Riden Access',
  });

  test('model: no class is invented', () {
    expect(ride.mainCategory, isNot('Standard'),
        reason: 'server sent vehicle_category=handicap; no main_category');
  });

  testWidgets('route card: no "Standard" chip on a handicap ride', (tester) async {
    useSurface(tester);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(SingleChildScrollView(
        child: RideRouteCard(booking: ride, onTrip: false, accent: Colors.blue),
      )),
    ));
    await tester.pump();
    expect(find.text('Riden Access'), findsOneWidget);
    expect(find.text('Standard'), findsNothing);
  });
}
