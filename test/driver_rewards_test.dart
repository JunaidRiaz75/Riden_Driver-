// Driver Referral + Ride Bonus (rewards contract, section B): parsing of
// GET /drivers/rewards, the repository (404 / null parts hide everything,
// failures keep what was shown, claim errors), the rewards pushes and the
// sign-up's optional referral code.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/driver_rewards.dart';
import 'package:riden_driver_app/screens/referral/driver_referral_widgets.dart';
import 'package:riden_driver_app/services/driver_rewards_push.dart';
import 'package:riden_driver_app/services/driver_rewards_repository.dart';
import 'package:riden_driver_app/services/notification_router.dart';

import 'support/device_harness.dart';
import 'support/rewards_fakes.dart';

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  group('parsing', () {
    test('both parts', () {
      final r = DriverRewards.fromJson({
        'ride_bonus': rideBonusJson(),
        'referral': referralJson(referrals: [referralRowJson()]),
      });
      final b = r.rideBonus!;
      expect(b.ridesDone, 3);
      expect(b.ridesTarget, 10);
      expect(b.ridesLeft, 7);
      expect(b.progress, closeTo(0.3, 1e-9));
      expect(b.unlocked, isFalse);
      final p = r.referral!;
      expect(p.code, 'K7MPX4');
      expect(p.referrals.single.firstName, 'Amrit');
      expect(p.referrals.single.statusLabel, 'In progress');
      expect(p.canClaim, isFalse);
    });

    test('null parts, and a body with nothing usable, are empty', () {
      expect(
        DriverRewards.fromJson({'ride_bonus': null, 'referral': null}).isEmpty,
        isTrue,
      );
      expect(DriverRewards.fromJson(null).isEmpty, isTrue);
      expect(
        DriverRewards.fromJson({
          'ride_bonus': {'rides_target': 0},
          'referral': 'x',
        }).isEmpty,
        isTrue,
      );
    });

    test('a referral with no code (program off, referrals in flight)', () {
      final p = ReferralProgram.tryParse({
        ...referralJson(referrals: [referralRowJson(status: 'under_review')]),
        'code': null,
        'share_url': null,
        'share_text': null,
      })!;
      expect(p.canShare, isFalse);
      expect(p.referrals.single.statusLabel, 'Under review');
    });

    test('unlocked when the target is reached or the status says so', () {
      expect(RideBonus.tryParse(rideBonusJson(done: 10))!.unlocked, isTrue);
      expect(
        RideBonus.tryParse(rideBonusJson(done: 9, status: 'earned'))!.unlocked,
        isTrue,
      );
    });

    test('share message adds the link once', () {
      final p = ReferralProgram.tryParse(referralJson())!;
      expect(
        p.shareMessage,
        'Drive with Riden — use my code K7MPX4. https://riden.ca/drive?ref=K7MPX4',
      );
      final inText = ReferralProgram.tryParse({
        ...referralJson(),
        'share_text': 'Join me: https://riden.ca/drive?ref=K7MPX4',
      })!;
      expect(inText.shareMessage, 'Join me: https://riden.ca/drive?ref=K7MPX4');
    });

    test('how it works uses the server numbers', () {
      final steps = ReferralHowItWorks.stepsFor(
        ReferralProgram.tryParse(referralJson())!,
      );
      expect(steps, hasLength(3));
      expect(steps[1], contains('10 rides within 60 days'));
      expect(steps[2], contains(r'$50'));
      expect(steps[2], contains(r'$25'));
    });
  });

  group('repository', () {
    test('404 (older server) is nothing to show', () async {
      final s = FakeRewardsServer(body: {'detail': 'Not Found'}, status: 404);
      expect(await s.repo.fetch(), isNull);
      expect(s.repo.current.value, isNull);
    });

    test('both parts null is nothing to show', () async {
      final s = FakeRewardsServer(body: {'ride_bonus': null, 'referral': null});
      expect(await s.repo.fetch(), isNull);
    });

    test('an answer is remembered for the ttl; force re-reads', () async {
      final s = FakeRewardsServer(body: {'ride_bonus': rideBonusJson()});
      expect((await s.repo.fetch())!.rideBonus, isNotNull);
      await s.repo.fetch();
      expect(s.gets, 1);
      await s.repo.fetch(force: true);
      expect(s.gets, 2);
    });

    test('a failure keeps what was shown', () async {
      final s = FakeRewardsServer(body: {'referral': referralJson()});
      await s.repo.fetch();
      s.status = 500;
      expect((await s.repo.fetch(force: true))!.referral, isNotNull);
      expect(s.repo.current.value!.referral!.code, 'K7MPX4');
    });

    test('claim sends the code upper-cased and re-reads', () async {
      final s = FakeRewardsServer(body: {'referral': referralJson()});
      final res = await s.repo.claim(' ab12cd ');
      expect(res.ok, isTrue);
      expect(jsonDecode(s.claims.single), {'code': 'AB12CD'});
      await Future<void>.delayed(Duration.zero);
      expect(s.gets, 1);
    });

    test('claim errors: the server message, else our copy for the code',
        () async {
      final s = FakeRewardsServer(
        claim: (_) => jsonResponse({
          'detail': {'code': 'REFERRAL_SELF', 'message': 'That is your own code.'},
        }, 422),
      );
      var res = await s.repo.claim('K7MPX4');
      expect(res.ok, isFalse);
      expect(res.code, 'REFERRAL_SELF');
      expect(res.message, 'That is your own code.');

      s.claim = (_) => jsonResponse({
            'detail': {'code': 'REFERRAL_ALREADY_SET'},
          }, 409);
      res = await s.repo.claim('K7MPX4');
      expect(res.code, 'REFERRAL_ALREADY_SET');
      expect(res.message, "You've already added a referral code.");

      s.claim = (_) => jsonResponse({'detail': 'Not Found'}, 404);
      res = await s.repo.claim('K7MPX4');
      expect(res.code, 'REFERRAL_OFF');

      final failing = DriverRewardsRepository(
        get: (_) async => jsonResponse({}),
        post: (_, _) async => throw Exception('offline'),
      );
      res = await failing.claim('K7MPX4');
      expect(res.message, DriverRewardsRepository.networkMessage);
    });
  });

  group('pushes', () {
    late List<String> notices;
    late int opened;
    late FakeRewardsServer server;
    final original = DriverRewardsRepository.I;

    setUp(() {
      notices = [];
      opened = 0;
      server = FakeRewardsServer(body: {'referral': referralJson()});
      DriverRewardsRepository.I = server.repo;
      DriverRewardsPush.notice = (t, m) => notices.add('$t|$m');
      DriverRewardsPush.openScreen = () => opened++;
    });
    tearDown(() {
      DriverRewardsRepository.I = original;
      DriverRewardsPush.resetForTests();
    });

    test('every server kind is recognised', () {
      for (final k in [
        'referral_joined',
        'referral_progress',
        'referral_earned',
        'referral_welcome_progress',
        'referral_welcome_earned',
        'ride_bonus_earned',
      ]) {
        expect(DriverRewardsPush.isKind(k), isTrue, reason: k);
      }
      expect(DriverRewardsPush.isKind('ride'), isFalse);
    });

    test('a tap opens the referral screen and re-reads', () async {
      final before = DriverRewardsRepository.changes.value;
      expect(
        DriverRewardsPush.handle({'type': 'referral_earned'}, opened: true),
        isTrue,
      );
      expect(opened, 1);
      expect(notices, isEmpty);
      expect(DriverRewardsRepository.changes.value, before + 1);
      await Future<void>.delayed(Duration.zero);
      expect(server.gets, 1);
    });

    test('foreground: a notice with the push text', () {
      DriverRewardsPush.handle(
        {'type': 'referral_joined', 'referral_id': 'r1'},
        opened: false,
        title: 'Driver Referral',
        body: 'Amrit joined with your code',
      );
      expect(notices, ['Driver Referral|Amrit joined with your code']);
      expect(opened, 0);
    });

    test('the router sends ride_bonus_earned here, not to the ride refresh',
        () {
      expect(
        NotificationRouter.openFromData({
          'type': 'ride_bonus_earned',
          'campaign_id': 'c1',
        }),
        isTrue,
      );
      expect(opened, 1);
    });
  });

  group('sign-up', () {
    late Wire wire;
    setUp(() {
      ScreenUtil.configure(
        data: const MediaQueryData(size: Size(390, 844)),
        designSize: const Size(390, 844),
        splitScreenMode: false,
        minTextAdapt: false,
      );
      resetDeviceState();
      Get.reset();
      wire = Wire();
    });

    Future<bool> register(String? code) {
      final auth = Get.put(AuthController());
      return withServer(
        wire,
        (req) => switch (req.url.path) {
          '/auth/register' => json({'success': true, 'message': 'ok'}),
          '/auth/login' => json({
              'access_token': 'a',
              'refresh_token': 'r',
              'token_type': 'bearer',
            }),
          '/users/me' => json({'id': '64f000000000000000000001'}),
          _ => json({'detail': 'nope'}, 404),
        },
        () => auth.register(
          firstName: 'Amrit',
          lastName: 'Singh',
          email: 'amrit@example.com',
          password: 'pw123456',
          passwordConfirmation: 'pw123456',
          phone: '+12045550100',
          gender: 'Male',
          marketId: 'm-wpg',
          referralCode: code,
        ),
      );
    }

    http.Request registerCall() => wire.to('POST /auth/register').single;

    test('sends referral_code when one was typed', () async {
      expect(await register(' k7mpx4 '), isTrue);
      expect(wire.bodyOf(registerCall())['referral_code'], 'K7MPX4');
    });

    test('no code: no referral_code key at all', () async {
      expect(await register('  '), isTrue);
      expect(wire.bodyOf(registerCall()).containsKey('referral_code'), isFalse);
    });
  });
}
