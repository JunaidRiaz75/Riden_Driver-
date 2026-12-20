import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Menu/Vehicles/vehicle_documents_sheet.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

import 'support/device_harness.dart';

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  Future<void> pumpSheet(
    WidgetTester tester,
    List<Map<String, dynamic>> documents,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    resetDeviceState();
    Get.reset();
    final auth = Get.put(AuthController());
    await auth.ready;
    auth.token.value = 'test-token';

    final wire = Wire();
    await withServer(
      wire,
      (request) {
        if (request.url.path.endsWith(
          '/driver/vehicle/v1/documents/checklist',
        )) {
          return json({'documents': documents});
        }
        return json({'detail': 'not found'}, 404);
      },
      () async {
        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => GetMaterialApp(
              home: const Scaffold(body: Text('Registration')),
            ),
          ),
        );
        Get.bottomSheet<void>(
          const VehicleDocumentsSheet(
            vehicleId: 'v1',
            closeAfterUpload: false,
            showContinueWhenComplete: true,
          ),
          isScrollControlled: true,
          enableDrag: false,
          isDismissible: false,
        );
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets(
    'Continue appears only when all required vehicle documents are uploaded',
    (tester) async {
      await pumpSheet(tester, [
        {
          'key': 'insurance',
          'label': 'Insurance',
          'uploaded': true,
          'status': 'pending',
        },
        {'key': 'inspection', 'label': 'Safety inspection', 'uploaded': false},
      ]);

      expect(find.byKey(const Key('vehicle-documents-continue')), findsNothing);
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.text('Vehicle Documents'), findsOneWidget);
    },
  );

  testWidgets('Continue closes the vehicle sheet after required uploads', (
    tester,
  ) async {
    await pumpSheet(tester, [
      {
        'key': 'insurance',
        'label': 'Insurance',
        'uploaded': true,
        'status': 'pending',
      },
      {
        'key': 'optional',
        'label': 'Optional record',
        'uploaded': false,
        'exempt': true,
      },
    ]);

    final continueButton = find.byKey(const Key('vehicle-documents-continue'));
    expect(continueButton, findsOneWidget);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    expect(find.text('Vehicle Documents'), findsNothing);
    expect(find.text('Registration'), findsOneWidget);
  });
}
