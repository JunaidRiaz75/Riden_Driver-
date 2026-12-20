import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_notice.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<void> pumpApp(WidgetTester tester) => tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => GetMaterialApp(
        theme: ThemeData.dark(),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    ),
  );

  testWidgets('a notice with Open: tapping Open runs the action', (
    tester,
  ) async {
    await pumpApp(tester);
    var opened = 0;
    LostItemNoticeView.show(
      LostItemNotice(
        title: 'Lost item reported',
        message: 'A passenger may have left something in your vehicle.',
        rideId: 'ride-1',
        onOpen: () => opened++,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Lost item reported'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);

    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(opened, 1);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    Get.closeAllSnackbars();
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('a notice without Open (mid-ride) has no Open button', (
    tester,
  ) async {
    await pumpApp(tester);
    LostItemNoticeView.show(
      const LostItemNotice(
        title: 'Lost item chat',
        message: 'You can open the chat after your ride.',
        rideId: 'ride-1',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Lost item chat'), findsOneWidget);
    expect(find.text('Open'), findsNothing);
    Get.closeAllSnackbars();
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });
}
