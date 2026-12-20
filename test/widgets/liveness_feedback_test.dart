
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/liveness_flow_controller.dart';
import 'package:riden_driver_app/models/liveness_result.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';
import 'package:riden_driver_app/widgets/liveness_feedback.dart';

import '../support/arsb_test_app.dart';

const _noise = LivenessResult(
  LivenessVerdict.retry,
  reason: 'Too much background noise - find a quieter spot',
);

void main() {
  arsbTestSetUp();
  tearDown(Get.reset);

  late int verified, retries, escalations;
  late LivenessFlowController controller;

  Future<void> pumpHost(
    WidgetTester tester, {
    bool dark = false,
    double textScale = 1,
    Size size = const Size(390, 844),
    bool disableAnimations = false,
  }) async {
    useSurface(tester, size: size);
    verified = retries = escalations = 0;
    controller = LivenessFlowController(
      onVerified: () => verified++,
      onRetryRequested: () => retries++,
      onEscalate: () => escalations++,
    );
    Get.put(controller);
    await tester.pumpWidget(
      arsbTestApp(
        LivenessFeedbackHost(
          controller: controller,
          child: const ColoredBox(
            color: Colors.black12,
            child: Center(child: Text('check-in screen')),
          ),
        ),
        dark: dark,
        textScale: textScale,
        size: size,
        disableAnimations: disableAnimations,
        scaffold: false,
      ),
    );
    await tester.pump();
  }

  group('flag off', () {
    testWidgets('only the child is in the tree and verdicts do nothing visible', (tester) async {
      await pumpHost(tester);
      expect(find.byType(SuccessTick), findsNothing);
      controller.submit(const LivenessResult(LivenessVerdict.pass));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Voice verified'), findsNothing);
      controller.reset();
      controller.submit(_noise);
      await tester.pumpAndSettle();
      expect(find.text("Let's try that again"), findsNothing);
      expect(find.text('check-in screen'), findsOneWidget);
    });
  });

  group('pass', () {
    setUp(() => ArsbUiFlags.livenessFeedback = true);

    testWidgets('a tick and "Voice verified" over the check-in, then it continues after 1.5 s', (tester) async {
      await pumpHost(tester);
      expect(find.byType(SuccessTick), findsNothing);
      controller.submit(const LivenessResult(LivenessVerdict.pass));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(SuccessTick), findsOneWidget);
      expect(find.text('Voice verified'), findsOneWidget);
      expect(find.text('check-in screen'), findsOneWidget); // still underneath
      expect(find.bySemanticsLabel('Voice verified'), findsOneWidget);
      expect(verified, 0);

      await tester.pump(const Duration(milliseconds: 1500));
      expect(verified, 1);
      expect(find.byType(SuccessTick), findsNothing);
      expect(find.text('Voice verified'), findsNothing);
    });

    testWidgets('the tick uses the 400 ms pop', (tester) async {
      await pumpHost(tester);
      controller.submit(const LivenessResult(LivenessVerdict.pass));
      await tester.pump();
      final tick = tester.widget<SuccessTick>(find.byType(SuccessTick));
      expect(tick.duration, const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 1600));
    });

    testWidgets('dark mode, 1.3x text, 320 px, reduced motion all render', (tester) async {
      await pumpHost(
        tester,
        dark: true,
        textScale: 1.3,
        size: const Size(320, 568),
        disableAnimations: true,
      );
      controller.submit(const LivenessResult(LivenessVerdict.pass));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Voice verified'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1600));
    });
  });

  group('retry', () {
    setUp(() => ArsbUiFlags.livenessFeedback = true);

    testWidgets('an amber sheet with the reason, the attempt counter and Try Again', (tester) async {
      await pumpHost(tester);
      controller.submit(_noise);
      await tester.pumpAndSettle();
      expect(find.text("Let's try that again"), findsOneWidget);
      expect(find.text('Too much background noise - find a quieter spot'), findsOneWidget);
      expect(find.text('Attempt 2 of 3'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('it cannot be dismissed by barrier, drag or back', (tester) async {
      await pumpHost(tester);
      controller.submit(_noise);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text("Let's try that again"), findsOneWidget);
      await tester.drag(find.text("Let's try that again"), const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(find.text("Let's try that again"), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text("Let's try that again"), findsOneWidget);
    });

    testWidgets('Try Again closes it and re-triggers recording', (tester) async {
      await pumpHost(tester);
      controller.submit(_noise);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text("Let's try that again"), findsNothing);
      expect(retries, 1);
      expect(controller.attempt.value, 2);
      expect(controller.phase.value, LivenessPhase.recording);
    });

    testWidgets('no reason from the server: a gentle fallback line', (tester) async {
      await pumpHost(tester);
      controller.submit(const LivenessResult(LivenessVerdict.retry));
      await tester.pumpAndSettle();
      expect(find.text("We couldn't verify that recording. Please try once more."), findsOneWidget);
    });

    testWidgets('the counter advances: 2 of 3 then 3 of 3', (tester) async {
      await pumpHost(tester);
      controller.submit(_noise);
      await tester.pumpAndSettle();
      expect(find.text('Attempt 2 of 3'), findsOneWidget);
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      controller.submit(_noise);
      await tester.pumpAndSettle();
      expect(find.text('Attempt 3 of 3'), findsOneWidget);
    });

    for (final dark in [false, true]) {
      testWidgets('renders at 0.85x / 1.3x text on 320 px (dark=$dark)', (tester) async {
        for (final scale in [0.85, 1.3]) {
          await pumpHost(
            tester,
            dark: dark,
            textScale: scale,
            size: const Size(320, 568),
          );
          controller.submit(_noise);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'scale $scale');
          expect(find.text('Try Again'), findsOneWidget);
          Get.reset();
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  });

  group('fail', () {
    setUp(() => ArsbUiFlags.livenessFeedback = true);

    Future<void> failAfterThree(WidgetTester tester) async {
      await pumpHost(tester);
      for (var i = 0; i < 2; i++) {
        controller.submit(_noise);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Try Again'));
        await tester.pumpAndSettle();
      }
      controller.submit(_noise); // 3rd attempt
      await tester.pumpAndSettle();
    }

    testWidgets('the third failed attempt shows the escalation sheet', (tester) async {
      await failAfterThree(tester);
      expect(find.text('Unable to verify voice'), findsOneWidget);
      expect(find.text('Your check-in has been escalated to dispatch.'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text("Let's try that again"), findsNothing);
    });

    testWidgets('an outright fail verdict does too', (tester) async {
      await pumpHost(tester);
      controller.submit(const LivenessResult(LivenessVerdict.fail));
      await tester.pumpAndSettle();
      expect(find.text('Unable to verify voice'), findsOneWidget);
    });

    testWidgets('error colour only on the icon and title; body is the default text colour', (tester) async {
      await failAfterThree(tester);
      final context = tester.element(find.text('Unable to verify voice'));
      final p = ArsbPalette.of(context);
      final title = tester.widget<Text>(find.text('Unable to verify voice'));
      final body = tester.widget<Text>(find.text('Your check-in has been escalated to dispatch.'));
      expect(title.style!.color, p.error);
      expect(body.style!.color, p.onSurface);
      expect(body.style!.color, isNot(p.error));
      final icon = tester.widget<Icon>(find.byIcon(Icons.mic_off_rounded));
      expect(icon.color, p.error);
    });

    testWidgets('not dismissible; Continue hands on to the escalation screen', (tester) async {
      await failAfterThree(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Unable to verify voice'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Unable to verify voice'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Unable to verify voice'), findsNothing);
      expect(escalations, 1);
    });
  });

  // TODO: integration - drive this host from the real voice check-in once the
  // M-02 channel (split/drv-voice-consent) lands: the check-in controller
  // forwards each LivenessResult.tryParse(frame) to LivenessFlowController
  // .submit, its recorder to onRetryRequested, and its escalation navigation
  // to onEscalate.
  test('integration stub', () {}, skip: 'needs the M-02 check-in channel');
}
