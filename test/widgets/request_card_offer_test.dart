// The offer card shows trip distance/time and the driver's estimated earning
// (driver_offer). Without an earning estimate it shows "—", never the rider
// fare (Amendment 3).

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/widgets/class_upgrade_label.dart';
import 'package:riden_driver_app/widgets/request_card.dart';

import '../support/arsb_test_app.dart';

String _richTexts(WidgetTester tester) => tester
    .widgetList<RichText>(find.byType(RichText))
    .map((r) => r.text.toPlainText())
    .join('\n');

Future<void> _pump(WidgetTester tester, BookingModel booking) async {
  useSurface(tester);
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => arsbTestApp(
        SingleChildScrollView(
          child: RequestCard(
            remainingSeconds: 7,
            progress: 0.7,
            booking: booking,
          ),
        ),
        scaffold: true,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  arsbTestSetUp();

  final base = <String, dynamic>{
    'id': '66f0c0ffee0000000000abcd',
    'status': 'requested',
    'currency': 'CAD',
    'pickup_address': '1 Main St',
    'dropoff_address': '2 Side St',
    'estimated_fare': 24.5,
    'estimated_distance_km': 12.3,
    'estimated_duration_min': 18,
  };

  testWidgets('earning + trip distance/time from driver_offer', (tester) async {
    await _pump(
      tester,
      BookingModel.fromJson({
        ...base,
        'driver_offer': {
          'driver_to_pickup_distance_km': 1.84,
          'driver_to_pickup_duration_min': 4.3,
          'pickup_to_destination_distance_km': 12.3,
          'pickup_to_destination_duration_min': 18,
          'driver_location_available': true,
          'estimated_driver_earning': 18.62,
          'currency': 'CAD',
        },
      }),
    );
    final text = _richTexts(tester);
    expect(text, contains(r'C$18.62'));
    expect(text, isNot(contains('24.50')));
    expect(text, contains('12.3 km trip'));
    expect(text, contains('18 mins trip'));
    expect(text, isNot(contains('away')));
    expect(find.text('Your est. earning'), findsOneWidget);
    expect(find.text('0:07'), findsOneWidget);
  });

  testWidgets('no driver_offer: a dash and the trip, never the rider fare', (
    tester,
  ) async {
    await _pump(tester, BookingModel.fromJson(base));
    final text = _richTexts(tester);
    expect(text, isNot(contains('24.50')));
    expect(text, contains('—'));
    expect(text, contains('12.3 km trip'));
    expect(text, contains('18 mins trip'));
    expect(text, isNot(contains('away')));
    expect(find.text('Rider fare'), findsNothing);
    expect(find.text('Earnings shown after trip'), findsOneWidget);
  });

  testWidgets('driver_earning_estimate on the ride (WS / new server)', (
    tester,
  ) async {
    await _pump(
      tester,
      BookingModel.fromJson({...base, 'driver_earning_estimate': 17.2}),
    );
    expect(_richTexts(tester), contains(r'C$17.20'));
    expect(_richTexts(tester), isNot(contains('24.50')));
  });

  testWidgets('an upgrade offer says which class the rider booked', (
    tester,
  ) async {
    await _pump(
      tester,
      BookingModel.fromJson({
        ...base,
        'product_name': 'Riden Standard',
        'driver_offer': {
          'estimated_driver_earning': 18.62,
          'currency': 'CAD',
          'requested_product_name': 'Riden Standard',
          'requested_category': 'standard',
          'is_class_upgrade': true,
        },
      }),
    );
    expect(find.byType(ClassUpgradeLabel), findsOneWidget);
    expect(find.text('Upgrade · Rider booked Riden Standard'), findsOneWidget);
    // The amount is still the booked class's earning.
    expect(_richTexts(tester), contains(r'C$18.62'));
  });

  testWidgets('no upgrade fields (current prod) or an exact offer: no label', (
    tester,
  ) async {
    await _pump(tester, BookingModel.fromJson(base));
    expect(find.textContaining('Upgrade'), findsNothing);
    await _pump(
      tester,
      BookingModel.fromJson({
        ...base,
        'driver_offer': {
          'requested_product_name': 'Riden Standard',
          'is_class_upgrade': false,
        },
      }),
    );
    expect(find.textContaining('Upgrade'), findsNothing);
  });
}
