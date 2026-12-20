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

import '../support/device_harness.dart';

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

  // The ONLY car of a newly registered driver, exactly as the backend
  // stores it: create_vehicle sets is_active=True for the first car but
  // never is_primary (Vehicle.is_primary defaults False; only
  // make_primary / the startup _repair_primaries set it). Approved later.
  final onlyCar = {
    'id': 'v1', 'model': 'Toyota Camry', 'plate_number': 'ABC-123',
    'category': 'standard', 'body_tag': 'standard', 'body_tag_display': 'Standard',
    'verification_status': 'approved', 'is_active': true, 'is_primary': false,
  };

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) return;
      onError?.call(d);
    };
    addTearDown(() => FlutterError.onError = onError);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => GetMaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(body: VehicleSettingsSheet(
          onHomePressed: () {}, onMenuPressed: () {}, onBackPressed: () {},
          onActionPressed: () {}, currentActionText: '', onAddNewCarPressed: () {},
        )),
      ),
    ));
    await tester.pump();
  }

  Finder row(String id) => find.byKey(ValueKey('active-vehicle-$id'));

  void setUpCar(Map<String, dynamic> garageRow) {
    resetDeviceState();
    Get.reset();
    Get.testMode = true;
    Get.put(AuthController());
    vc = Get.put<VehicleController>(_FakeVehicles()) as _FakeVehicles;
    final card = _car(onlyCar);
    vc.vehicleModel.value = card.model;
    vc.licensePlate.value = card.plate;
    vc.currentVehicle.value = card;
    vc.garage.assignAll([_car(garageRow)]);
  }

  testWidgets('the only (active) car is shown as the Active Vehicle', (tester) async {
    setUpCar({...onlyCar, 'can_make_primary': true});
    await pump(tester);
    expect(
      find.descendant(of: row('v1'), matching: find.byIcon(Icons.radio_button_checked)),
      findsOneWidget,
      reason: 'is_active=true, is_primary=false: the car rides go to should be checked',
    );
  });

  testWidgets('while online, the car being driven is not greyed out as "go offline to switch"', (tester) async {
    // /all while online: primary_block() returns GO_OFFLINE_FIRST because
    // the car is not (is_primary and is_active).
    setUpCar({...onlyCar, 'can_make_primary': false,
      'can_make_primary_reason': 'GO_OFFLINE_FIRST',
      'can_make_primary_message': 'Go offline to switch vehicles'});
    await pump(tester);
    expect(find.descendant(of: row('v1'), matching: find.text('Go offline to switch vehicles')),
        findsNothing);
  });
}
