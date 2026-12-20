// Vehicle Settings → "Active Vehicle": one radio-like choice over the
// garage. The active car is checked, approved cars can be picked (calls
// make-primary), the rest are greyed out with the server's reason and
// ignore taps. Each row shows the body tag.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Menu/Vehicles/vehicle_settings.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/models/driver_vehicle.dart';

import 'support/device_harness.dart';

class _FakeVehicles extends VehicleController {
  final switched = <String>[];

  @override
  Future<void> refreshData() async {} // no start-up network fetches

  @override
  Future<void> fetchMyVehicle() async {}

  @override
  Future<void> fetchGarage() async {}

  @override
  Future<bool> makePrimary(String vehicleId) async {
    switched.add(vehicleId);
    return true;
  }
}

DriverVehicle _car(Map<String, dynamic> j) => DriverVehicle.fromJson(j);

void main() {
  installFakeSecureStorage();
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  late _FakeVehicles vc;

  setUp(() {
    resetDeviceState();
    Get.reset();
    Get.testMode = true;
    Get.put(AuthController());
    vc = Get.put<VehicleController>(_FakeVehicles()) as _FakeVehicles;
    final active = _car({
      'id': 'v1',
      'model': 'Toyota Camry',
      'plate_number': 'ABC-123',
      'category': 'standard',
      'body_tag': 'standard',
      'body_tag_display': 'Standard',
      'verification_status': 'approved',
      'is_primary': true,
      'can_make_primary': true,
    });
    vc.vehicleModel.value = active.model;
    vc.licensePlate.value = active.plate;
    vc.currentVehicle.value = active;
    vc.garage.assignAll([
      active,
      _car({
        'id': 'v2',
        'model': 'Honda CR-V',
        'plate_number': 'XYZ-9',
        'category': 'standard',
        'body_tag': 'suv',
        'verification_status': 'approved',
        'can_make_primary': true,
      }),
      _car({
        'id': 'v3',
        'model': 'Toyota Sienna',
        'plate_number': 'VAN-1',
        'category': 'van',
        'body_tag': 'van_xl',
        'body_tag_display': 'Van / XL',
        'verification_status': 'pending',
        'can_make_primary': false,
        'can_make_primary_reason': 'VEHICLE_NOT_APPROVED',
        'can_make_primary_message': 'Waiting for Riden to approve this car.',
      }),
    ]);
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // The test font (Ahem) is far wider than Poppins: the card's existing
    // three-column details row overflows here but not on a device.
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return;
      onError?.call(d);
    };
    addTearDown(() => FlutterError.onError = onError);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => GetMaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: VehicleSettingsSheet(
              onHomePressed: () {},
              onMenuPressed: () {},
              onBackPressed: () {},
              onActionPressed: () {},
              currentActionText: '',
              onAddNewCarPressed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Finder row(String id) => find.byKey(ValueKey('active-vehicle-$id'));

  testWidgets('the active car is checked; each row shows its tag', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Active Vehicle'), findsOneWidget);
    expect(
      find.descendant(of: row('v1'), matching: find.byIcon(Icons.radio_button_checked)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row('v2'), matching: find.text('SUV · XYZ-9')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row('v3'), matching: find.text('Van / XL · VAN-1')),
      findsOneWidget,
    );
    // The card above shows the active car's tag as its class.
    expect(find.text('Standard'), findsWidgets);
  });

  testWidgets('picking an approved car calls make-primary', (tester) async {
    await pump(tester);
    await tester.ensureVisible(row('v2'));
    await tester.tap(row('v2'));
    await tester.pump();
    expect(vc.switched, ['v2']);
  });

  testWidgets('a car that cannot be active is disabled with the reason', (
    tester,
  ) async {
    await pump(tester);
    expect(
      find.descendant(
        of: row('v3'),
        matching: find.text('Waiting for Riden to approve this car.'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(row('v3'));
    await tester.tap(row('v3'), warnIfMissed: false);
    await tester.pump();
    // Tapping the checked car does nothing either.
    await tester.ensureVisible(row('v1'));
    await tester.tap(row('v1'), warnIfMissed: false);
    await tester.pump();
    expect(vc.switched, isEmpty);
  });
}
