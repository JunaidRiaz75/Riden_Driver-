// Driver Referral + Ride Bonus UI (rewards contract, section B): the gold
// Ride Bonus card and the "Driver Referral >" row on Home Options appear only
// when GET /drivers/rewards returns them (an older server's 404 or null parts
// leave the sheet as it was), the Driver Referral screen (copy, share, how it
// works, totals, list, empty state, claim errors) and the sign-up field.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Home_options/driver_rewards_section.dart';
import 'package:riden_driver_app/auth/sign_up_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/screens/referral/driver_referral_screen.dart';

import '../support/arsb_test_app.dart';
import '../support/device_harness.dart';
import '../support/rewards_fakes.dart';

void main() {
  installFakeSecureStorage();
  arsbTestSetUp();
  Get.testMode = true;

  setUp(() {
    ScreenUtil.configure(
      data: const MediaQueryData(size: Size(390, 844)),
      designSize: const Size(390, 844),
      splitScreenMode: false,
      minTextAdapt: false,
    );
  });

  Future<void> pumpSlots(
    WidgetTester tester,
    FakeRewardsServer server, {
    bool dark = false,
    VoidCallback? onReferral,
  }) async {
    useSurface(tester);
    await tester.pumpWidget(
      arsbTestApp(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RideBonusSlot(repository: server.repo),
            DriverReferralSlot(repository: server.repo, onTap: onReferral),
          ],
        ),
        dark: dark,
      ),
    );
    await tester.pumpAndSettle();
  }

  group('Home Options', () {
    testWidgets('404 (older server): no card, no row', (tester) async {
      final s = FakeRewardsServer(body: {'detail': 'Not Found'}, status: 404);
      await pumpSlots(tester, s);
      expect(s.gets, 1);
      expect(find.byKey(const ValueKey('home-options-ride-bonus')), findsNothing);
      expect(
        find.byKey(const ValueKey('home-options-driver-referral')),
        findsNothing,
      );
      expect(tester.getSize(find.byType(RideBonusSlot)).height, 0);
      expect(tester.getSize(find.byType(DriverReferralSlot)).height, 0);
    });

    testWidgets('both parts null: nothing', (tester) async {
      await pumpSlots(
        tester,
        FakeRewardsServer(body: {'ride_bonus': null, 'referral': null}),
      );
      expect(find.byKey(const ValueKey('home-options-ride-bonus')), findsNothing);
      expect(find.text('Driver Referral'), findsNothing);
    });

    testWidgets('the gold card: x of N, N more rides, amount', (tester) async {
      await pumpSlots(
        tester,
        FakeRewardsServer(body: {'ride_bonus': rideBonusJson()}),
      );
      expect(find.byKey(const ValueKey('home-options-ride-bonus')), findsOneWidget);
      expect(find.text('Ride Bonus'), findsOneWidget);
      expect(find.text('7 more rides to unlock'), findsOneWidget);
      expect(find.text('3 of 10 rides completed'), findsOneWidget);
      expect(find.text(r'C$25'), findsOneWidget);
      expect(find.text('bonus'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.byKey(const ValueKey('ride-bonus-thumb')), findsOneWidget);
      // Only the bonus came back: no referral row.
      expect(find.text('Driver Referral'), findsNothing);
    });

    testWidgets('one ride left reads singular; dark mode renders', (
      tester,
    ) async {
      await pumpSlots(
        tester,
        FakeRewardsServer(body: {'ride_bonus': rideBonusJson(done: 9)}),
        dark: true,
      );
      expect(find.text('1 more ride to unlock'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unlocked state', (tester) async {
      await pumpSlots(
        tester,
        FakeRewardsServer(
          body: {'ride_bonus': rideBonusJson(done: 10, status: 'earned')},
        ),
      );
      expect(find.text('Unlocked — on your next payout'), findsOneWidget);
      expect(find.text('10 of 10 rides completed'), findsOneWidget);
      expect(find.textContaining('more ride'), findsNothing);
    });

    testWidgets('referral row also shows while referrals are only in flight',
        (tester) async {
      await pumpSlots(
        tester,
        FakeRewardsServer(
          body: {
            'referral': {...referralJson(), 'code': null, 'share_url': null},
          },
        ),
      );
      expect(find.text('Driver Referral'), findsOneWidget);
    });

    testWidgets('referral row shows and opens the screen', (tester) async {
      var taps = 0;
      await pumpSlots(
        tester,
        FakeRewardsServer(body: {'referral': referralJson()}),
        onReferral: () => taps++,
      );
      expect(find.byKey(const ValueKey('home-options-ride-bonus')), findsNothing);
      expect(find.text('Driver Referral'), findsOneWidget);
      await tester.tap(find.text('Driver Referral'));
      expect(taps, 1);
    });
  });

  group('Driver Referral screen', () {
    late List<String> notices;
    late List<String> copied;
    late List<String> shared;

    setUp(() {
      DriverReferralScreen.resetForTests();
      notices = [];
      copied = [];
      shared = [];
      DriverReferralScreen.notice = (ok, t, m) =>
          notices.add('${ok ? 'ok' : 'err'}|$t|$m');
      DriverReferralScreen.copy = (t) async => copied.add(t);
      DriverReferralScreen.share = (t) async => shared.add(t);
    });

    Future<void> pump(WidgetTester tester, FakeRewardsServer s) async {
      useSurface(tester, size: const Size(390, 1400));
      await tester.pumpWidget(
        arsbTestApp(DriverReferralScreen(repository: s.repo), scaffold: false),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('code: tap to copy; Share sends text + link', (tester) async {
      await pump(tester, FakeRewardsServer(body: {'referral': referralJson()}));
      expect(find.text('K7MPX4'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('referral-code')));
      await tester.pump();
      expect(copied, ['K7MPX4']);
      expect(notices, ['ok|Code copied|K7MPX4']);

      await tester.tap(find.byKey(const ValueKey('referral-share')));
      await tester.pump();
      expect(shared.single, contains('K7MPX4'));
      expect(shared.single, contains('https://riden.ca/drive?ref=K7MPX4'));
    });

    testWidgets('how it works, totals and the list', (tester) async {
      await pump(
        tester,
        FakeRewardsServer(
          body: {
            'referral': referralJson(
              referrals: [
                referralRowJson(),
                referralRowJson(name: 'Jas', done: 10, status: 'paid'),
              ],
            ),
          },
        ),
      );
      expect(find.text('How it works'), findsOneWidget);
      expect(find.textContaining('10 rides within 60 days'), findsOneWidget);
      expect(find.textContaining(r'You get C$50, they get C$25'), findsOneWidget);
      expect(find.byKey(const ValueKey('referral-earned')), findsOneWidget);
      expect(find.text(r'C$50.00'), findsOneWidget);
      expect(find.text(r'C$25.00'), findsOneWidget);
      expect(find.text('Amrit'), findsOneWidget);
      expect(find.text('4 of 10 rides'), findsOneWidget);
      expect(find.text('In progress'), findsOneWidget);
      expect(find.textContaining('Complete by'), findsOneWidget);
      expect(find.text('Jas'), findsOneWidget);
      expect(find.text('Paid'), findsOneWidget);
      expect(find.byKey(const ValueKey('referral-empty')), findsNothing);
      // Not a new driver: no claim box.
      expect(find.byKey(const ValueKey('referral-claim')), findsNothing);
    });

    testWidgets('program off with referrals in flight: list, no code', (
      tester,
    ) async {
      final s = FakeRewardsServer(
        body: {
          'referral': {
            ...referralJson(
              referrals: [referralRowJson(status: 'under_review')],
            ),
            'code': null,
            'share_url': null,
            'share_text': null,
            'referred_by': 'Jas',
          },
        },
      );
      await pump(tester, s);
      expect(find.byKey(const ValueKey('referral-code')), findsNothing);
      expect(find.byKey(const ValueKey('referral-share')), findsNothing);
      expect(find.byKey(const ValueKey('referral-paused')), findsOneWidget);
      expect(find.text('How it works'), findsNothing);
      expect(find.text('Amrit'), findsOneWidget);
      expect(find.text('Under review'), findsOneWidget);
      expect(find.text("You joined with Jas's code."), findsOneWidget);
    });

    testWidgets('empty state', (tester) async {
      await pump(tester, FakeRewardsServer(body: {'referral': referralJson()}));
      expect(find.byKey(const ValueKey('referral-empty')), findsOneWidget);
      expect(find.text('No referrals yet'), findsOneWidget);
    });

    testWidgets('program off: says so', (tester) async {
      await pump(tester, FakeRewardsServer(body: {}, status: 404));
      expect(find.byKey(const ValueKey('referral-unavailable')), findsOneWidget);
    });

    testWidgets('claim: the server error is shown', (tester) async {
      final s = FakeRewardsServer(
        body: {'referral': referralJson(canClaim: true)},
        claim: (_) => jsonResponse({
          'detail': {
            'code': 'REFERRAL_INVALID',
            'message': 'We could not find that code.',
          },
        }, 422),
      );
      await pump(tester, s);
      expect(find.text('Have a referral code?'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('referral-claim-field')),
        'nope12',
      );
      await tester.tap(find.byKey(const ValueKey('referral-claim-apply')));
      await tester.pumpAndSettle();
      expect(s.claims.single, '{"code":"NOPE12"}');
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('referral-claim-error')))
            .data,
        'We could not find that code.',
      );
      expect(notices.last, startsWith("err|Couldn't add the code|"));
    });

    testWidgets('claim: success re-reads', (tester) async {
      final s = FakeRewardsServer(
        body: {'referral': referralJson(canClaim: true)},
      );
      await pump(tester, s);
      final before = s.gets;
      s.body = {'referral': referralJson()};
      await tester.enterText(
        find.byKey(const ValueKey('referral-claim-field')),
        'AB12CD',
      );
      await tester.tap(find.byKey(const ValueKey('referral-claim-apply')));
      await tester.pumpAndSettle();
      expect(notices.last, startsWith('ok|Referral code added'));
      expect(s.gets, greaterThan(before));
      expect(find.byKey(const ValueKey('referral-claim')), findsNothing);
      expect(find.byKey(const ValueKey('referral-claim-error')), findsNothing);
    });
  });

  testWidgets('sign-up has the optional referral code field', (tester) async {
    resetDeviceState();
    Get.reset();
    Get.put(AuthController());
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      previous?.call(details);
    };
    addTearDown(() => FlutterError.onError = previous);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await withServer(Wire(), (_) => json([], 200), () async {
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => const GetMaterialApp(home: SignupScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    });
    expect(find.byKey(const Key('signup-referral-code')), findsOneWidget);
    expect(find.text('Referral code (optional)'), findsOneWidget);
    Get.reset();
  });
}
