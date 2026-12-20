// Precise pickups on the heading-to-pickup sheet: the rider's place name,
// the back-lane chip / road, the whole rider note in a highlighted box and
// the "Booking for" driver note. Without the new fields nothing is added.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Ride/pickup_details_sheet.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/widgets/pickup_spot_details.dart';

import 'support/arsb_test_app.dart';

final _longNote = List.filled(
  10,
  'Gate code is 4410#, then the second door on the left past the bins.',
).join(' ');

Map<String, dynamic> _ride([Map<String, dynamic> extra = const {}]) => {
  'id': '66f0c0ffee0000000000abce',
  'status': 'driver_assigned',
  'currency': 'CAD',
  'pickup_lat': 49.8951,
  'pickup_lng': -97.1384,
  'pickup_address': '1485 Portage Ave, Winnipeg',
  'dropoff_address': '4700 Kingsway',
  ...extra,
};

Future<void> _pump(
  WidgetTester tester,
  BookingModel booking, {
  Size size = const Size(390, 844),
  bool dark = false,
  bool isActiveRide = false,
}) async {
  useSurface(tester, size: size);
  Get.put(TrackingService());
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        PickupDetailsSheet(
          booking: booking,
          isActiveRide: isActiveRide,
          onActionPressed: () {},
          onCancelPressed: () {},
          onEarlyDropOff: () {},
          actionButtonText: 'Heading To Your Pick Up',
        ),
        size: size,
        dark: dark,
        scaffold: true,
      ),
    ),
  );
  await tester.pump();
}

/// Lets the sheet collapse (it peeks open for 2 s), then tears down.
Future<void> _finish(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpWidget(const SizedBox());
  Get.delete<TrackingService>(force: true);
}

void main() {
  arsbTestSetUp();

  testWidgets('absent fields: no pickup details card, subtitle as today', (
    tester,
  ) async {
    await _pump(tester, BookingModel.fromJson(_ride()));
    expect(find.byKey(PickupSpotCard.cardKey), findsNothing);
    expect(find.byKey(BackLaneChip.chipKey), findsNothing);
    expect(find.text("Rider's note"), findsNothing);
    expect(find.textContaining('at 1485 Portage Ave'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('place name, back lane chip, full note and driver note', (
    tester,
  ) async {
    await _pump(
      tester,
      BookingModel.fromJson(
        _ride({
          'pickup_place_name': 'Polo Park – Door 3',
          'pickup_road': 'Back lane',
          'pickup_kind': 'back_lane',
          'pickup_note': _longNote,
          'driver_note': 'Booking for: Sam (+1 204 555 0100)',
        }),
      ),
    );
    expect(find.byKey(PickupSpotCard.cardKey), findsOneWidget);
    expect(find.byKey(const ValueKey('pickup-place-name')), findsOneWidget);
    expect(find.textContaining('at Polo Park – Door 3'), findsOneWidget);
    expect(find.byKey(BackLaneChip.chipKey), findsOneWidget);
    expect(find.byKey(const ValueKey('pickup-road')), findsNothing);
    expect(find.text("Rider's note"), findsOneWidget);
    // The whole note, never cut short.
    final note = tester.widget<Text>(find.text(_longNote));
    expect(note.maxLines, isNull);
    expect(find.text('Booking for: Sam (+1 204 555 0100)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('street road, no note: road line, no note box', (tester) async {
    await _pump(
      tester,
      BookingModel.fromJson(
        _ride({'pickup_road': 'Portage Ave', 'pickup_kind': 'street'}),
      ),
    );
    expect(find.byKey(PickupSpotCard.cardKey), findsOneWidget);
    expect(find.text('Portage Ave'), findsOneWidget);
    expect(find.byKey(BackLaneChip.chipKey), findsNothing);
    expect(find.byKey(PickupSpotCard.noteKey), findsNothing);
    await _finish(tester);
  });

  testWidgets('driver note alone still shows', (tester) async {
    await _pump(
      tester,
      BookingModel.fromJson(_ride({'driver_note': 'Booking for: Sam'})),
    );
    expect(find.byKey(PickupSpotCard.driverNoteKey), findsOneWidget);
    expect(find.byKey(const ValueKey('pickup-place-name')), findsNothing);
    await _finish(tester);
  });

  testWidgets('on trip: no pickup details', (tester) async {
    await _pump(
      tester,
      BookingModel.fromJson(
        _ride({'pickup_note': 'Blue bin', 'pickup_kind': 'back_lane'}),
      ),
      isActiveRide: true,
    );
    expect(find.byKey(PickupSpotCard.cardKey), findsNothing);
    await _finish(tester);
  });

  for (final dark in const [false, true]) {
    testWidgets('320 px, long strings, expanded + collapsed: no overflow '
        '(dark $dark)', (tester) async {
      await _pump(
        tester,
        BookingModel.fromJson(
          _ride({
            'pickup_address':
                '1485 Portage Avenue West, Unit 2200, St James, Winnipeg, '
                'Manitoba R3G 0W4, Canada',
            'pickup_place_name':
                'CF Polo Park Shopping Centre – North Entrance by the Food '
                'Court Doors next to the Parkade Elevators',
            'pickup_road': 'Portage Avenue Westbound Service Road Lane East',
            'pickup_kind': 'back_lane',
            'pickup_note': _longNote,
            'driver_note':
                'Booking for: Samantha Alexandra Richardson-Montgomery '
                '(+1 204 555 0100)',
          }),
        ),
        size: const Size(320, 568),
        dark: dark,
      );
      expect(find.byKey(PickupSpotCard.cardKey), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Collapsed: the back-lane chip rides in the one-line state row.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(PickupSpotCard.cardKey), findsNothing);
      expect(find.byKey(BackLaneChip.chipKey), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  }
}
