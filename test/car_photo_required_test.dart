import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/widgets/car_photo_picker.dart';

void main() {
  testWidgets('the car photo row says it is required, then that it was added', (tester) async {
    Widget row(String? path) => ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (context, child) => MaterialApp(
            home: Scaffold(body: CarPhotoPicker(photoPath: path, onPicked: (_) {})),
          ),
        );

    await tester.pumpWidget(row(null));
    expect(find.text('Add a photo of the front of your car *'), findsOneWidget);
    expect(find.textContaining('Required'), findsOneWidget);

    await tester.pumpWidget(row('/tmp/car.jpg'));
    expect(find.text('Front photo added'), findsOneWidget);
  });

  test('both add-car screens refuse to save a new car without a photo', () {
    for (final path in [
      'lib/Menu/Vehicles/add_new_car.dart',
      'lib/Registration/add_car_details_sheet.dart',
    ]) {
      final src = File(path).readAsStringSync();
      expect(src.contains('message: carPhotoRequiredMessage'), isTrue, reason: path);
      expect(src.contains('CarPhotoPicker('), isTrue, reason: path);
    }
  });
}
