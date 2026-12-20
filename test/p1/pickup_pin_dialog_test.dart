// The pickup-PIN dialog: the "New PIN" hint, the red "PIN is missing" notice
// in its place, and the typed digits clearing when the rider makes a new PIN.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/widgets/pickup_pin_dialog.dart';

void main() {
  Future<String?> open(
    WidgetTester tester, {
    String? notice,
    Listenable? reset,
  }) async {
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    String? result = 'unset';
    Get.dialog<String>(
      PickupPinDialog(notice: notice, reset: reset),
      barrierDismissible: false,
    ).then((v) => result = v);
    await tester.pumpAndSettle();
    return result;
  }

  String richText(WidgetTester tester) => tester
      .widgetList<RichText>(find.byType(RichText))
      .map((r) => r.text.toPlainText())
      .join('|');

  testWidgets('shows the New PIN hint line', (tester) async {
    await open(tester);
    expect(
      richText(tester),
      contains(
        'Ask the rider for their 4-digit code before starting the trip. '
        'If they can\'t find it, they can tap New PIN in their app.',
      ),
    );
    expect(find.byKey(const ValueKey('pin-notice')), findsNothing);
    expect(find.text('Enter pickup PIN'), findsOneWidget);
  });

  testWidgets('the missing-PIN notice replaces the hint above empty digits', (
    tester,
  ) async {
    await open(tester, notice: PickupPinDialog.missingNotice);
    expect(find.byKey(const ValueKey('pin-notice')), findsOneWidget);
    expect(
      find.text(
        'This ride\'s PIN is missing. Ask the rider to tap New PIN in their '
        'app, then enter it here.',
      ),
      findsOneWidget,
    );
    expect(richText(tester), isNot(contains('4-digit code')));
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('reset clears the typed digits; Start returns what is typed', (
    tester,
  ) async {
    final reset = ValueNotifier<int>(0);
    await open(tester, reset: reset);
    await tester.enterText(find.byType(TextField), '29');
    expect(find.text('29'), findsOneWidget);
    reset.value++;
    await tester.pump();
    expect(find.text('29'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.enterText(find.byType(TextField), '4821');
    await tester.tap(find.text('Start trip'));
    await tester.pumpAndSettle();
    expect(find.text('Enter pickup PIN'), findsNothing);
  });
}
