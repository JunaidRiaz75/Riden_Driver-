import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/widgets/vehicle_facts_fields.dart';

Widget _app(Widget home) => ScreenUtilInit(
  designSize: const Size(390, 844),
  builder: (_, _) => MaterialApp(home: Scaffold(body: home)),
);

/// The vehicle form asks for facts only — never a class / category.
void main() {
  testWidgets(
    'facts fields: body type, seats, powertrain, wheelchair; no class picker',
    (tester) async {
      bool? wheelchair;
      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: VehicleFactsFields(
              bodyType: 'minivan',
              seats: '7',
              wheelchairAccessible: false,
              powertrain: 'electric',
              onBodyType: (_) {},
              onSeats: (_) {},
              onWheelchair: (v) => wheelchair = v,
              onPowertrain: (_) {},
            ),
          ),
        ),
      );
      expect(find.text('Minivan'), findsOneWidget);
      expect(find.text('7 Passengers'), findsOneWidget);
      expect(find.text('Electric'), findsOneWidget);
      expect(find.text('Wheelchair accessible'), findsOneWidget);
      expect(find.textContaining('Category'), findsNothing);
      expect(find.textContaining('Class'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('vehicle-wheelchair')));
      expect(wheelchair, isTrue);
    },
  );

  testWidgets('Electric chip', (tester) async {
    await tester.pumpWidget(_app(const Center(child: ElectricVehicleChip())));
    expect(find.text('Electric'), findsOneWidget);
  });
}
