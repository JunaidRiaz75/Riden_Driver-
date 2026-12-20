// P9-05: a failed document upload shows RidenSnackbar.error (inside
// AuthController.uploadDocument / uploadVehicleDocument), then the sheet's
// onSubmit used to call Get.back() "to close the confirmation sheet"
// (documents_sheet.dart, compliance_screen.dart, vehicle_documents_sheet.dart,
// add_new_car.dart). With GetX 4.7 Get.back() closes an open snackbar instead
// of the route, so the error vanished and the sheet stayed. The call sites
// now use closeSheetRoute(sheetContext).
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Menu/Document/close_sheet.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

const _error = 'File content does not match its declared type.';

Future<void> _app(WidgetTester t) => t.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) =>
          GetMaterialApp(home: const Scaffold(body: Text('LIST'))),
    ));

void main() {
  testWidgets('failed upload: error stays visible and the sheet closes',
      (t) async {
    await _app(t);
    late BuildContext sheetContext;
    Get.bottomSheet(Builder(builder: (c) {
      sheetContext = c;
      return const Material(
          child: SizedBox(height: 200, child: Text('CONFIRM SHEET')));
    }));
    await t.pumpAndSettle();
    expect(find.text('CONFIRM SHEET'), findsOneWidget);

    // what uploadDocument does on a non-2xx, then what onSubmit does next
    RidenSnackbar.error(title: 'Error', message: _error);
    closeSheetRoute(sheetContext);
    // let the sheet's exit animation run (several frames), well inside the
    // snackbar's display time
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }

    final sheetOpen = find.text('CONFIRM SHEET').evaluate().isNotEmpty;
    final errorShown = find.text(_error).evaluate().isNotEmpty;
    final pageStill = find.text('LIST').evaluate().isNotEmpty;
    // drain snackbar timers
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(errorShown, isTrue, reason: 'error snackbar was dismissed');
    expect(sheetOpen, isFalse, reason: 'the confirmation sheet did not close');
    expect(pageStill, isTrue);
  });

  testWidgets('a sheet the driver already dismissed: the page is not popped',
      (t) async {
    await t.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => GetMaterialApp(
          home: const Scaffold(body: Text('ROOT'))),
    ));
    Get.to(() => const Scaffold(body: Text('LIST')));
    await t.pumpAndSettle();
    late BuildContext sheetContext;
    Get.bottomSheet(Builder(builder: (c) {
      sheetContext = c;
      return const Material(
          child: SizedBox(height: 200, child: Text('CONFIRM SHEET')));
    }));
    await t.pumpAndSettle();
    Navigator.of(sheetContext).pop(); // drag-dismissed during the upload
    await t.pumpAndSettle();

    closeSheetRoute(sheetContext);
    await t.pumpAndSettle();
    expect(find.text('LIST'), findsOneWidget);
  });
}
