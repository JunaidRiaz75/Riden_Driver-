// Pickup spots on the heading-to-pickup sheet: the venue's name, the spot's
// name + level beside a "Pickup spot" chip, the spot's instructions under
// "How to find your rider", then the rider's note and the "Booking for"
// line. Collapsed, the compact "Pickup spot" chip rides in the state row.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Ride/pickup_details_sheet.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/widgets/pickup_spot_details.dart';

import 'support/arsb_test_app.dart';

final _longHowTo = List.filled(
  8,
  'Take the elevator to Level 2 of the parkade and follow the green signs.',
).join(' ');

Map<String, dynamic> _ride([Map<String, dynamic> extra = const {}]) => {
  'id': '66f0c0ffee0000000000abce',
  'status': 'driver_assigned',
  'currency': 'CAD',
  'pickup_lat': 49.9045,
  'pickup_lng': -97.2269,
  'pickup_address': '2000 Wellington Ave, Winnipeg',
  'dropoff_address': '4700 Kingsway',
  ...extra,
};

const _spot = <String, dynamic>{
  'pickup_place_name': 'YWG Airport',
  'pickup_road': 'Rideshare zone',
  'pickup_kind': 'spot',
  'pickup_venue_name': 'YWG Airport',
  'pickup_spot_name': 'Rideshare zone',
  'pickup_spot_level': 'Level 2',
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
Future<void> _collapse(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _finish(WidgetTester tester) async {
  await _collapse(tester);
  await tester.pumpWidget(const SizedBox());
  Get.delete<TrackingService>(force: true);
}

void main() {
  arsbTestSetUp();

  testWidgets('venue, spot + level, how-to box, note, booking-for', (
    tester,
  ) async {
    await _pump(
      tester,
      BookingModel.fromJson(
        _ride({
          ..._spot,
          'pickup_spot_instructions': _longHowTo,
          'pickup_note': 'Blue suitcase',
          'driver_note': 'Booking for: Sam (+1 204 555 0100)',
        }),
      ),
    );
    expect(find.byKey(PickupSpotCard.cardKey), findsOneWidget);
    final title = tester.widget<Text>(
      find.byKey(const ValueKey('pickup-place-name')),
    );
    expect(title.data, 'YWG Airport');
    expect(find.textContaining('at YWG Airport'), findsOneWidget);
    expect(find.byKey(PickupSpotChip.chipKey), findsOneWidget);
    expect(find.byKey(BackLaneChip.chipKey), findsNothing);
    expect(find.text('Rideshare zone · Level 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('pickup-road')), findsNothing);
    expect(find.text('How to find your rider'), findsOneWidget);
    // The whole instructions, never cut short.
    expect(tester.widget<Text>(find.text(_longHowTo)).maxLines, isNull);
    expect(find.text("Rider's note"), findsOneWidget);
    expect(find.text('Booking for: Sam (+1 204 555 0100)'), findsOneWidget);
    // Order: instructions, then the rider's note, then booking-for.
    final howY = tester
        .getTopLeft(find.byKey(PickupSpotCard.spotInstructionsKey))
        .dy;
    final noteY = tester.getTopLeft(find.byKey(PickupSpotCard.noteKey)).dy;
    final bookY = tester
        .getTopLeft(find.byKey(PickupSpotCard.driverNoteKey))
        .dy;
    expect(howY, lessThan(noteY));
    expect(noteY, lessThan(bookY));
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });

  testWidgets('spot without instructions: no how-to box', (tester) async {
    await _pump(tester, BookingModel.fromJson(_ride(_spot)));
    expect(find.byKey(PickupSpotChip.chipKey), findsOneWidget);
    expect(find.byKey(PickupSpotCard.spotInstructionsKey), findsNothing);
    expect(find.text('How to find your rider'), findsNothing);
    await _finish(tester);
  });

  testWidgets('absent spot fields: Part 1 sheet (back lane) unchanged', (
    tester,
  ) async {
    await _pump(
      tester,
      BookingModel.fromJson(
        _ride({
          'pickup_place_name': 'Polo Park – Door 3',
          'pickup_kind': 'back_lane',
          'pickup_note': 'Blue bin',
        }),
      ),
    );
    expect(find.byKey(BackLaneChip.chipKey), findsOneWidget);
    expect(find.byKey(PickupSpotChip.chipKey), findsNothing);
    expect(find.text('How to find your rider'), findsNothing);
    expect(find.textContaining('at Polo Park – Door 3'), findsOneWidget);
    await _collapse(tester);
    expect(find.byKey(BackLaneChip.chipKey), findsOneWidget);
    expect(find.byKey(PickupSpotChip.chipKey), findsNothing);
    await _finish(tester);
  });

  testWidgets('no pickup fields: no card, subtitle as today', (tester) async {
    await _pump(tester, BookingModel.fromJson(_ride()));
    expect(find.byKey(PickupSpotCard.cardKey), findsNothing);
    expect(find.byKey(PickupSpotChip.chipKey), findsNothing);
    expect(find.textContaining('at 2000 Wellington Ave'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('on trip: no spot chip or card', (tester) async {
    await _pump(
      tester,
      BookingModel.fromJson(_ride(_spot)),
      isActiveRide: true,
    );
    expect(find.byKey(PickupSpotCard.cardKey), findsNothing);
    await _collapse(tester);
    expect(find.byKey(PickupSpotChip.chipKey), findsNothing);
    await _finish(tester);
  });

  for (final dark in const [false, true]) {
    testWidgets('320 px, long venue / spot / instructions, expanded + '
        'collapsed: no overflow (dark $dark)', (tester) async {
      await _pump(
        tester,
        BookingModel.fromJson(
          _ride({
            ..._spot,
            'pickup_address':
                '2000 Wellington Avenue, Unit 249, St James, Winnipeg, '
                'Manitoba R3H 1C2, Canada',
            'pickup_venue_name':
                'Winnipeg James Armstrong Richardson International Airport '
                'Main Terminal Building',
            'pickup_spot_name':
                'Rideshare and Taxi Pickup Zone next to the Parkade '
                'Elevators by Door 5',
            'pickup_spot_level': 'Level 2 (Departures, Outer Curb Lane)',
            'pickup_spot_instructions': _longHowTo,
            'pickup_note': List.filled(
              8,
              'I have two big suitcases and a stroller, please help.',
            ).join(' '),
            'driver_note':
                'Booking for: Samantha Alexandra Richardson-Montgomery '
                '(+1 204 555 0100)',
          }),
        ),
        size: const Size(320, 568),
        dark: dark,
      );
      expect(find.byKey(PickupSpotCard.cardKey), findsOneWidget);
      expect(find.byKey(PickupSpotCard.spotInstructionsKey), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Collapsed: the compact "Pickup spot" chip in the one-line row.
      await _collapse(tester);
      expect(find.byKey(PickupSpotCard.cardKey), findsNothing);
      expect(find.byKey(PickupSpotChip.chipKey), findsOneWidget);
      expect(find.byKey(BackLaneChip.chipKey), findsNothing);
      expect(tester.takeException(), isNull);
      await _finish(tester);
    });
  }
}
