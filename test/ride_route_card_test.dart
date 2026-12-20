import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/models/booking_model.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('shows a numbered stop marker and destination flag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final booking = BookingModel.fromJson({
      'id': 'ride-123',
      'status': 'started',
      'pickup_address': 'Pickup address',
      'dropoff_address': 'Destination address',
      'stops': [
        {
          'lat': 31.55,
          'lng': 74.35,
          'address':
              'Added stop address with a longer description that wraps onto another line',
          'status': 'pending',
        },
      ],
      'destination_address': 'Destination address',
    });

    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: Scaffold(
            body: SingleChildScrollView(
              child: RideRouteCard(
                booking: booking,
                onTrip: true,
                accent: RideCardPalette.green,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('STOP 1'), findsOneWidget);
    expect(
      find.text(
        'Added stop address with a longer description that wraps onto another line',
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.location_on_rounded), findsOneWidget);
    expect(find.byIcon(Icons.flag_rounded), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ride-route-stop-marker-1')),
        matching: find.byType(Text),
      ),
      findsNothing,
    );

    final pickupMarker = tester.getCenter(
      find.byKey(const ValueKey('ride-route-pickup-marker')),
    );
    final pickupRect = tester.getRect(
      find.byKey(const ValueKey('ride-route-pickup-marker')),
    );
    final stopMarker = tester.getCenter(
      find.byKey(const ValueKey('ride-route-stop-marker-1')),
    );
    final stopRect = tester.getRect(
      find.byKey(const ValueKey('ride-route-stop-marker-1')),
    );
    final destinationMarker = tester.getCenter(
      find.byKey(const ValueKey('ride-route-destination-marker')),
    );
    final firstLine = tester.getRect(
      find.byKey(const ValueKey('ride-route-dotted-line-0')),
    );
    final secondLine = tester.getRect(
      find.byKey(const ValueKey('ride-route-dotted-line-1')),
    );
    final destinationRect = tester.getRect(
      find.byKey(const ValueKey('ride-route-destination-marker')),
    );
    expect((firstLine.center.dx - pickupMarker.dx).abs(), lessThan(1));
    expect((firstLine.center.dx - stopMarker.dx).abs(), lessThan(1));
    expect((secondLine.center.dx - destinationMarker.dx).abs(), lessThan(1));
    expect(firstLine.top, greaterThan(pickupRect.bottom));
    expect((firstLine.bottom - stopRect.top).abs(), lessThan(1));
    expect((secondLine.top - stopRect.bottom).abs(), lessThan(1));
    expect((secondLine.bottom - destinationRect.top).abs(), lessThan(1));
    expect((stopMarker.dx - pickupMarker.dx).abs(), lessThan(1));
    expect((stopMarker.dx - destinationMarker.dx).abs(), lessThan(1));
    expect(firstLine.height, greaterThan(20));
    expect(secondLine.height, greaterThan(firstLine.height));
  });
}
