import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/dev/arsb_ui_gallery.dart';

import '../support/arsb_test_app.dart';

void main() {
  arsbTestSetUp();

  testWidgets('the debug gallery builds every section in light and dark without errors', (tester) async {
    ArsbUiGallery.enableAllFlags();
    useSurface(tester, size: const Size(390, 3000));
    for (final dark in [false, true]) {
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(const ArsbUiGallery(), dark: dark, scaffold: false),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull, reason: 'dark=$dark');
      for (final s in ArsbUiGallery.sections) {
        expect(find.text(s.title), findsOneWidget);
      }
    }
  });

  test('the gallery is only reachable in debug / profile builds', () {
    expect(ArsbUiFlags.galleryAvailable, isTrue);
  });
}
