import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/widgets/swipe_down_dismissible.dart';

void main() {
  testWidgets(
    'slow handle drags follow the finger and dismiss past threshold',
    (tester) async {
      final key = GlobalKey<SwipeDownDismissibleState>();
      var dismissCount = 0;
      const panelKey = Key('panel');

      await tester.pumpWidget(
        MaterialApp(
          home: SwipeDownDismissible(
            key: key,
            handleOnly: true,
            onDismiss: () => dismissCount++,
            child: const SizedBox(key: panelKey, height: 100, width: 100),
          ),
        ),
      );

      final initialTop = tester.getTopLeft(find.byKey(panelKey)).dy;
      key.currentState!.handleExternalDragUpdate(40);
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(panelKey)).dy, initialTop + 40);

      key.currentState!.handleExternalDragEnd(0);
      await tester.pumpAndSettle();
      expect(dismissCount, 0);
      expect(tester.getTopLeft(find.byKey(panelKey)).dy, initialTop);

      key.currentState!.handleExternalDragUpdate(80);
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(panelKey)).dy, initialTop + 80);

      key.currentState!.handleExternalDragEnd(0);
      await tester.pumpAndSettle();
      expect(dismissCount, 1);
    },
  );
}
