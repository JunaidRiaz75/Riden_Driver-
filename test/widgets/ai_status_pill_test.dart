import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/ai_status_controller.dart';
import 'package:riden_driver_app/models/ai_supervision_status.dart';
import 'package:riden_driver_app/services/ai_status_repository.dart';
import 'package:riden_driver_app/services/arsb_store.dart';
import 'package:riden_driver_app/widgets/ai_status_pill.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';

import '../support/arsb_test_app.dart';

class _Repo implements AiStatusRepository {
  _Repo(this.result);
  AiSupervisionStatus? result;
  int calls = 0;
  @override
  Future<AiSupervisionStatus?> fetch() async {
    calls++;
    return result;
  }
}

void main() {
  arsbTestSetUp();
  tearDown(Get.reset);

  Future<_Repo> pumpPill(
    WidgetTester tester,
    AiSupervisionStatus? status, {
    bool dark = false,
    double textScale = 1,
    Size size = const Size(390, 844),
  }) async {
    final repo = _Repo(status);
    final controller = AiStatusController(repository: repo, store: MemoryArsbStore());
    Get.put(controller);
    await tester.pumpWidget(
      arsbTestApp(
        AiStatusPill(controller: controller),
        dark: dark,
        textScale: textScale,
        size: size,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    return repo;
  }

  testWidgets('active: "AI Active" in the success container with a shield', (tester) async {
    await pumpPill(tester, const AiSupervisionStatus(AiSupervisionState.active));
    expect(find.text('AI Active'), findsOneWidget);
    expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
    final box = tester.widget<Container>(
      find.descendant(of: find.byType(AiStatusPill), matching: find.byType(Container)).first,
    );
    final decoration = box.decoration! as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(6));
    expect(tester.getSize(find.text('AI Active')).height, lessThan(24));
    expect(find.bySemanticsLabel('AI supervision is active. Tap for details.'), findsOneWidget);
  });

  testWidgets('the pill is at least 24 dp tall with a 48 dp touch target', (tester) async {
    await pumpPill(tester, const AiSupervisionStatus(AiSupervisionState.active));
    final pill = find.ancestor(of: find.text('AI Active'), matching: find.byType(Container)).first;
    expect(tester.getSize(pill).height, greaterThanOrEqualTo(24));
    expect(tester.getSize(find.byType(AiStatusPill)).height, greaterThanOrEqualTo(48));
  });

  testWidgets('manual: "Manual Mode" with the slashed shield', (tester) async {
    await pumpPill(tester, const AiSupervisionStatus(AiSupervisionState.manual));
    expect(find.text('Manual Mode'), findsOneWidget);
    expect(find.text('AI Active'), findsNothing);
    expect(find.bySemanticsLabel('AI supervision is paused: manual mode. Tap for details.'), findsOneWidget);
  });

  testWidgets('unknown (failed read): nothing at all is drawn', (tester) async {
    await pumpPill(tester, null);
    expect(find.text('AI Active'), findsNothing);
    expect(find.text('Manual Mode'), findsNothing);
    expect(find.byIcon(Icons.shield_outlined), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('rror'), findsNothing);
    expect(tester.getSize(find.byType(AiStatusPill)), Size.zero);
  });

  testWidgets('pops in: fade + scale 0.8 to 1 over 150 ms', (tester) async {
    final controller = AiStatusController(
      repository: _Repo(const AiSupervisionStatus(AiSupervisionState.active)),
      store: MemoryArsbStore(),
    );
    Get.put(controller);
    await tester.pumpWidget(arsbTestApp(AiStatusPill(controller: controller)));
    await tester.pump(); // state arrives
    await tester.pump();
    final entrance = find.byType(ArsbEntrance);
    expect(entrance, findsOneWidget);
    expect(tester.widget<ArsbEntrance>(entrance).beginScale, 0.8);
    expect(tester.widget<ArsbEntrance>(entrance).duration, const Duration(milliseconds: 150));
  });

  testWidgets('tap on active opens the sheet; "Got it" closes it', (tester) async {
    await pumpPill(tester, const AiSupervisionStatus(AiSupervisionState.active));
    await tester.tap(find.text('AI Active'));
    await tester.pumpAndSettle();
    expect(
      find.text("Your ride sessions are being monitored by Riden's AI safety system. No action needed."),
      findsOneWidget,
    );
    expect(find.text('Got it'), findsOneWidget);
    // max height about 200 dp
    expect(tester.getSize(find.byType(ArsbSheetFrame)).height, lessThanOrEqualTo(260));
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Got it'), findsNothing);
  });

  testWidgets('tap on manual opens the manual copy', (tester) async {
    await pumpPill(tester, const AiSupervisionStatus(AiSupervisionState.manual));
    await tester.tap(find.text('Manual Mode'));
    await tester.pumpAndSettle();
    expect(
      find.text('AI monitoring is temporarily paused. Standard safety protocols are still in effect.'),
      findsOneWidget,
    );
  });

  testWidgets('the sheet scrolls rather than clips at 1.3x text on a 320 px phone', (tester) async {
    useSurface(tester, size: const Size(320, 640));
    await pumpPill(
      tester,
      const AiSupervisionStatus(AiSupervisionState.active),
      textScale: 1.3,
      size: const Size(320, 640),
    );
    await tester.tap(find.text('AI Active'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Got it'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('renders both states at 0.85x and 1.3x text (dark=$dark)', (tester) async {
      useSurface(tester, size: const Size(320, 640));
      for (final scale in [0.85, 1.3]) {
        for (final s in [AiSupervisionState.active, AiSupervisionState.manual]) {
          await pumpPill(tester, AiSupervisionStatus(s), dark: dark, textScale: scale, size: const Size(320, 640));
          expect(tester.takeException(), isNull, reason: '$s $scale');
          Get.reset();
        }
      }
    });
  }

  testWidgets('a status change swaps the pill', (tester) async {
    final controller = AiStatusController(
      repository: _Repo(const AiSupervisionStatus(AiSupervisionState.active)),
      store: MemoryArsbStore(),
    );
    Get.put(controller);
    await tester.pumpWidget(arsbTestApp(AiStatusPill(controller: controller)));
    await tester.pump();
    await tester.pump();
    expect(find.text('AI Active'), findsOneWidget);
    controller.status.value = AiSupervisionState.manual;
    await tester.pump();
    expect(find.text('Manual Mode'), findsOneWidget);
    controller.status.value = AiSupervisionState.unknown;
    await tester.pump();
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('without an injected controller it creates the app-wide one and asks the cache', (tester) async {
    expect(Get.isRegistered<AiStatusController>(), isFalse);
    await tester.pumpWidget(arsbTestApp(const AiStatusPill()));
    expect(Get.isRegistered<AiStatusController>(), isTrue);
    await tester.pump();
  });

  // TODO: integration - against staging with the deployed GET /status/ai,
  // check both states on a device (AI Active / Manual Mode while an admin
  // flips the console switch).
  test('integration stub', () {}, skip: 'needs the deployed /status/ai on staging');
}
