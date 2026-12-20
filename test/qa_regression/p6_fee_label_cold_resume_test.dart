// P6-03: after a cold resume at the pickup (arrivedAtPickupTime == null), the
// server's waiting_fee_started notice is passed in as waitingFeeLabel but the
// sheet ignores it (and never reports the wait as shown for the no-show call).
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Ride/pickup_details_sheet.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/no_show.dart';
import 'package:riden_driver_app/services/tracking_service.dart';

import '../support/arsb_test_app.dart';

void main() {
  arsbTestSetUp();
  const rideId = '66f0c0ffee0000000000abcd';
  final booking = BookingModel.fromJson({
    'id': rideId, 'status': 'driver_arrived', 'currency': 'CAD',
    'pickup_address': '1 Main St', 'dropoff_address': '2 Side St',
  });

  testWidgets('cold resume + server says paid waiting started', (tester) async {
    useSurface(tester);
    Get.put(TrackingService());
    final exposure = WaitCountdownExposure();
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        PickupDetailsSheet(
          booking: booking, onActionPressed: () {},
          onCancelPressed: () {}, onEarlyDropOff: () {},
          actionButtonText: 'Start Ride',
          arrivedAtPickupTime: null, // cold resume: local arrival time unknown
          waitingFeeLabel: 'Paid waiting started',
          waitCountdown: exposure,
        ),
        scaffold: true,
      ),
    ));
    await tester.pump();
    final shown = find.textContaining('Paid waiting started').evaluate().isNotEmpty;
    final reported = exposure.isShowing(rideId);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox());
    Get.delete<TrackingService>(force: true);
    expect(shown, isTrue, reason: 'server notice must be visible');
    expect(reported, isTrue, reason: 'wait shown -> countdown_shown evidence');
  });
}
