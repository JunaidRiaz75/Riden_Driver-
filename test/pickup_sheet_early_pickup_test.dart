// The collapsed pickup sheet must fit the Early Pickup swipe row (heading to
// pickup): it used to overflow by ~7 px on an iPhone 17 with a home indicator.
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Ride/pickup_details_sheet.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/tracking_service.dart';

import 'support/arsb_test_app.dart';

void main() {
  arsbTestSetUp();

  final booking = BookingModel.fromJson({
    'id': '66f0c0ffee0000000000abce',
    'status': 'driver_assigned',
    'currency': 'CAD',
    'pickup_address': '601 W Cordova St',
    'dropoff_address': '4700 Kingsway',
  });

  for (final size in const [Size(402, 874), Size(390, 844), Size(375, 667)]) {
    testWidgets('collapsed with Early Pickup: no overflow at $size', (tester) async {
      useSurface(tester, size: size);
      tester.view.padding = const FakeViewPadding(bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      Get.put(TrackingService());
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            PickupDetailsSheet(
              booking: booking,
              onActionPressed: () {},
              onCancelPressed: () {},
              onEarlyDropOff: () {},
              onEarlyPickup: () {},
              actionButtonText: 'Heading To Your Pick Up',
            ),
            scaffold: true,
          ),
        ),
      );
      // The sheet peeks open, then collapses after 2 s.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Early Pickup'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      Get.delete<TrackingService>(force: true);
    });
  }
}
