import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_banner.dart';
import 'package:riden_driver_app/services/lost_item_inbox.dart';
import 'package:riden_driver_app/services/lost_item_push.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final originalBusy = LostItemPush.isBusy;
  final originalOpen = LostItemPush.openChat;
  final originalNotice = LostItemPush.showNotice;
  late List<String> opened;

  setUp(() {
    opened = [];
    LostItemPush.isBusy = () => false;
    LostItemPush.openChat = opened.add;
    LostItemPush.showNotice = (_) {};
    LostItemPush.resetForTest();
    LostItemInbox.I.clear();
  });

  tearDown(() {
    LostItemPush.isBusy = originalBusy;
    LostItemPush.openChat = originalOpen;
    LostItemPush.showNotice = originalNotice;
    LostItemInbox.I.clear();
  });

  Future<void> pump(WidgetTester tester, {bool suppress = false}) =>
      tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => GetMaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LostItemBanner(suppress: suppress),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  testWidgets('nothing shows when no chat is waiting', (tester) async {
    await pump(tester);
    expect(find.text('Lost item reported'), findsNothing);
  });

  testWidgets('a parked chat shows a banner whose Open goes to the chat', (
    tester,
  ) async {
    await pump(tester);
    LostItemInbox.I.add('ride-9', caseId: 'c9');
    await tester.pump();
    expect(find.text('Lost item reported'), findsOneWidget);

    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(opened, ['ride-9']);
    expect(LostItemInbox.I.contains('ride-9'), isFalse);
    await tester.pump();
    expect(find.text('Lost item reported'), findsNothing);
  });

  testWidgets('dismissing the banner removes the alert and opens nothing', (
    tester,
  ) async {
    await pump(tester);
    LostItemInbox.I.add('ride-9');
    await tester.pump();
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pump();
    expect(LostItemInbox.I.alerts, isEmpty);
    expect(opened, isEmpty);
    expect(find.text('Lost item reported'), findsNothing);
  });

  testWidgets('a message flags it; several waiting are counted', (
    tester,
  ) async {
    await pump(tester);
    LostItemInbox.I.add('ride-1');
    LostItemInbox.I.add('ride-2', hasNewMessage: true);
    await tester.pump();
    expect(find.text('New message about a lost item'), findsOneWidget);
    expect(find.textContaining('1 more waiting'), findsOneWidget);
  });

  testWidgets('hidden while a ride screen is up, back when it ends', (
    tester,
  ) async {
    LostItemInbox.I.add('ride-9');
    await pump(tester, suppress: true);
    expect(find.text('Lost item reported'), findsNothing);
    await pump(tester, suppress: false);
    await tester.pump();
    expect(find.text('Lost item reported'), findsOneWidget);
  });

  testWidgets('Open mid-ride (a ride began) does not navigate', (tester) async {
    await pump(tester);
    LostItemInbox.I.add('ride-9');
    await tester.pump();
    LostItemPush.isBusy = () => true;
    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(opened, isEmpty);
  });
}
