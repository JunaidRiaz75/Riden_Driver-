import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/controllers/risk_challenge_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/offer_risk.dart';
import 'package:riden_driver_app/services/risk_challenge_repository.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';
import 'package:riden_driver_app/widgets/otp_pin_input.dart';
import 'package:riden_driver_app/widgets/request_card.dart';
import 'package:riden_driver_app/widgets/risk_challenge.dart';

import '../support/arsb_test_app.dart';

class _Repo implements RiskChallengeRepository {
  _Repo(this.answer);
  RiskVerifyOutcome Function(String code) answer;
  final List<String> codes = [];

  @override
  Future<RiskVerifyOutcome> verify({required String rideId, required String code}) async {
    codes.add(code);
    return answer(code);
  }
}

const _challenge = OfferRisk(RiskAction.challenge, reason: "Unusual pickup pattern - confirm the passenger's code");

void main() {
  arsbTestSetUp();
  tearDown(Get.reset);

  late int verified;
  late List<RiskDeclineReason> declined;
  late _Repo repo;

  Future<void> pumpGate(
    WidgetTester tester, {
    OfferRisk risk = _challenge,
    bool alreadyVerified = false,
    bool dark = false,
    double textScale = 1,
    Size size = const Size(390, 844),
    bool disableAnimations = false,
    RiskVerifyOutcome Function(String)? answer,
  }) async {
    useSurface(tester, size: size);
    verified = 0;
    declined = [];
    repo = _Repo(answer ?? (code) => code == '1234' ? RiskVerifyOutcome.verified : RiskVerifyOutcome.incorrect);
    await tester.pumpWidget(
      arsbTestApp(
        RiskChallengeGate(
          rideId: 'ride-1',
          risk: risk,
          alreadyVerified: alreadyVerified,
          repository: repo,
          onVerified: () => verified++,
          onDeclined: declined.add,
          child: const Center(child: Text('OFFER CARD')),
        ),
        scaffold: false,
        dark: dark,
        textScale: textScale,
        size: size,
        disableAnimations: disableAnimations,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> type(WidgetTester tester, String code) async {
    await tester.enterText(find.byType(TextField), code);
    await tester.pump();
  }

  group('flag off, or no challenge: only the offer', () {
    testWidgets('flag off', (tester) async {
      await pumpGate(tester);
      expect(find.text('OFFER CARD'), findsOneWidget);
      expect(find.byType(RiskChallengeScreen), findsNothing);
      expect(find.byType(OtpPinInput), findsNothing);
    });

    for (final risk in [
      OfferRisk.none,
      const OfferRisk(RiskAction.allow),
      const OfferRisk(RiskAction.block),
      const OfferRisk(RiskAction.flag, reason: 'x'),
    ]) {
      testWidgets('flag on, ${risk.action.name}: no UI change', (tester) async {
        ArsbUiFlags.riskChallenge = true;
        await pumpGate(tester, risk: risk);
        expect(find.text('OFFER CARD'), findsOneWidget);
        expect(find.byType(RiskChallengeScreen), findsNothing);
      });
    }

    testWidgets('an offer already verified is not asked again', (tester) async {
      ArsbUiFlags.riskChallenge = true;
      await pumpGate(tester, alreadyVerified: true);
      expect(find.text('OFFER CARD'), findsOneWidget);
    });
  });

  group('the interstitial', () {
    setUp(() => ArsbUiFlags.riskChallenge = true);

    testWidgets('a full screen with the shield, title, the server\'s reason and four boxes', (tester) async {
      await pumpGate(tester);
      expect(find.byType(RiskChallengeScreen), findsOneWidget);
      expect(find.text('OFFER CARD'), findsNothing);
      expect(find.byType(Scaffold), findsOneWidget); // a screen, not a sheet
      expect(find.byType(BottomSheet), findsNothing);
      final shield = tester.widget<Icon>(find.byIcon(Icons.verified_user_rounded));
      expect(shield.size, 48);
      expect(find.text('Booking Verification'), findsOneWidget);
      expect(find.text("Unusual pickup pattern - confirm the passenger's code"), findsOneWidget);
      expect(find.byType(OtpPinInput), findsOneWidget);
      expect(find.text('Attempt 1 of 3'), findsOneWidget);
      expect(tester.getSize(find.byType(Scaffold)), const Size(390, 844));
    });

    testWidgets('no reason from the server: a neutral line', (tester) async {
      await pumpGate(tester, risk: const OfferRisk(RiskAction.challenge));
      expect(find.text('Please verify this booking before accepting.'), findsOneWidget);
    });

    testWidgets('a 30-second ring sits top right and counts down', (tester) async {
      await pumpGate(tester);
      expect(find.byType(CountdownRing), findsOneWidget);
      // 300 ms have passed while pumping the entrance.
      expect(find.text('30'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('25'), findsOneWidget);
      final ring = tester.getRect(find.byType(CountdownRing));
      final screen = tester.getRect(find.byType(Scaffold));
      expect(ring.size, const Size(32, 32)); // the safety check's ring
      expect(ring.right, greaterThan(screen.right - 40));
      expect(ring.top, lessThan(screen.top + 60));
      await tester.pump(const Duration(seconds: 30)); // let it end
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('Verify is disabled until all four digits are in', (tester) async {
      await pumpGate(tester);
      bool enabled() => tester.getSemantics(find.widgetWithText(ArsbButton, 'Verify')).flagsCollection.isEnabled.toString() != 'Tristate.isFalse';
      expect(find.widgetWithText(ArsbButton, 'Verify'), findsOneWidget);
      expect(tester.widget<ArsbButton>(find.byType(ArsbButton)).onPressed, isNull);
      await type(tester, '123');
      expect(tester.widget<ArsbButton>(find.byType(ArsbButton)).onPressed, isNull);
      await type(tester, '1234');
      expect(tester.widget<ArsbButton>(find.byType(ArsbButton)).onPressed, isNotNull);
      expect(enabled, isNotNull);
      await tester.pump(const Duration(seconds: 31));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the right code cross-fades to the offer card (300 ms) and reports it', (tester) async {
      await pumpGate(tester);
      await type(tester, '1234');
      await tester.tap(find.text('Verify'));
      await tester.pump(); // verify() runs
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.codes, ['1234']);
      expect(find.text('OFFER CARD'), findsOneWidget); // fading in
      expect(find.byType(RiskChallengeScreen), findsOneWidget); // fading out
      expect(find.byType(FadeTransition), findsWidgets);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(RiskChallengeScreen), findsNothing);
      expect(find.text('OFFER CARD'), findsOneWidget);
      expect(verified, 1);
    });

    testWidgets('a wrong code: boxes clear, "Incorrect code", Attempt 2 of 3, boxes shake', (tester) async {
      await pumpGate(tester);
      await type(tester, '0000');
      await tester.tap(find.text('Verify'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final p = ArsbPalette.of(tester.element(find.byType(RiskChallengeScreen)));
      expect(find.text('Incorrect code'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Incorrect code')).style!.color, p.error);
      expect(find.text('Attempt 2 of 3'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
      final slide = tester.widget<SlideTransition>(find.descendant(of: find.byType(OtpPinInput), matching: find.byType(SlideTransition)));
      expect(slide.position.value.dx.abs(), greaterThan(0));
      await tester.pump(const Duration(milliseconds: 500));
      expect(slide.position.value, Offset.zero);
      expect(find.text('OFFER CARD'), findsNothing);
      await tester.pump(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('typing again removes the error line', (tester) async {
      await pumpGate(tester);
      await type(tester, '0000');
      await tester.tap(find.text('Verify'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Incorrect code'), findsOneWidget);
      await type(tester, '5');
      expect(find.text('Incorrect code'), findsNothing);
      await tester.pump(const Duration(seconds: 31));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the third wrong code says so, then declines the offer', (tester) async {
      await pumpGate(tester);
      for (var i = 0; i < 3; i++) {
        await type(tester, '0000');
        await tester.tap(find.text('Verify'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Too many incorrect attempts'), findsOneWidget);
      expect(find.text('Attempt 3 of 3'), findsOneWidget);
      expect(declined, isEmpty);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(declined, [RiskDeclineReason.tooManyAttempts]);
    });

    testWidgets('at zero: "Time\'s up", then the offer is declined', (tester) async {
      await pumpGate(tester);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text("Time's up"), findsOneWidget);
      expect(declined, isEmpty);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(declined, [RiskDeclineReason.timeUp]);
    });

    testWidgets('a failed check is not an attempt: a calm message and a retry', (tester) async {
      await pumpGate(tester, answer: (_) => RiskVerifyOutcome.unavailable);
      await type(tester, '1234');
      await tester.tap(find.text('Verify'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text("Couldn't verify right now. Please try again."), findsOneWidget);
      expect(find.text('Attempt 1 of 3'), findsOneWidget);
      expect(find.text('Incorrect code'), findsNothing);
      await tester.pump(const Duration(seconds: 31));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('leaving the screen cancels the countdown (no pending timers)', (tester) async {
      await pumpGate(tester);
      await tester.pumpWidget(const SizedBox());
      // Disposing the screen cancelled its timers: the framework would fail
      // this test with "A Timer is still pending" otherwise.
    });

    for (final dark in [false, true]) {
      testWidgets('0.85x and 1.3x text on 320 px (dark=$dark)', (tester) async {
        for (final scale in [0.85, 1.3]) {
          await pumpGate(tester, dark: dark, textScale: scale, size: const Size(320, 568));
          await type(tester, '12');
          expect(tester.takeException(), isNull, reason: 'scale $scale');
          expect(find.text('Verify'), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
          Get.reset();
        }
      });
    }

    testWidgets('reduced motion: the offer appears without a cross-fade', (tester) async {
      await pumpGate(tester, disableAnimations: true);
      await type(tester, '1234');
      await tester.tap(find.text('Verify'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(RiskChallengeScreen), findsNothing);
      expect(find.text('OFFER CARD'), findsOneWidget);
    });
  });

  group('the flag dot on a booking card', () {
    BookingModel booking(OfferRisk risk) =>
        BookingModel.fromJson({
          'id': 'r1',
          'pickup_address': '1 Main St',
          'dropoff_address': '2 Side St',
          'risk_action': risk.action == RiskAction.none ? null : risk.action.name,
        });

    Future<void> pumpCard(WidgetTester tester, OfferRisk risk) async {
      useSurface(tester);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => arsbTestApp(
            SingleChildScrollView(
              child: RequestCard(remainingSeconds: 8, progress: 0.8, booking: booking(risk)),
            ),
            scaffold: true,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('flag on + flagged offer: an 8 dp amber dot', (tester) async {
      ArsbUiFlags.riskChallenge = true;
      await pumpCard(tester, const OfferRisk(RiskAction.flag));
      expect(find.byType(RiskFlagBadge), findsOneWidget);
      final p = ArsbPalette.of(tester.element(find.byType(RiskFlagBadge)));
      final dot = tester.widgetList<Container>(find.descendant(of: find.byType(RiskFlagBadge), matching: find.byType(Container))).first;
      expect((dot.decoration! as BoxDecoration).color, p.warning);
      expect(tester.getSize(find.descendant(of: find.byType(RiskFlagBadge), matching: find.byType(Container)).first), const Size(8, 8));
      // top-right of the card
      final card = tester.getRect(find.byType(RequestCard));
      final badge = tester.getRect(find.byType(RiskFlagBadge));
      expect(badge.center.dx, greaterThan(card.center.dx));
      expect(badge.center.dy, lessThan(card.center.dy + 200));
    });

    testWidgets('long-press shows "Flagged for review"', (tester) async {
      ArsbUiFlags.riskChallenge = true;
      await pumpCard(tester, const OfferRisk(RiskAction.flag));
      await tester.longPress(find.byType(RiskFlagBadge));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Flagged for review'), findsWidgets);
      expect(find.bySemanticsLabel('Flagged for review'), findsWidgets);
    });

    testWidgets('flag off, or any other action: no dot', (tester) async {
      await pumpCard(tester, const OfferRisk(RiskAction.flag));
      expect(find.byType(RiskFlagBadge), findsNothing);
      ArsbUiFlags.riskChallenge = true;
      for (final a in [RiskAction.none, RiskAction.allow, RiskAction.block, RiskAction.challenge]) {
        await pumpCard(tester, OfferRisk(a));
        expect(find.byType(RiskFlagBadge), findsNothing, reason: a.name);
      }
    });
  });

  // TODO: integration - on the real Home a challenged offer must (a) show this
  // screen before the Accept card, (b) not start its 10 s offer window until
  // verified, (c) decline through BookingController.declineRide on time-up /
  // three wrong codes. Needs the risk engine to send risk_action and a
  // verification endpoint, so it runs against staging.
  test('integration stub', () {}, skip: 'needs the risk engine on staging');
}
