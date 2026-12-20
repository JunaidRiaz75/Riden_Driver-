// Hours-of-service rules (owner, 2026-12-03): 14 h on duty (13 h driving +
// 1 h other), 70 h on duty in any 7 days, 8 h off resets the day.
// GET /drivers/hos adds cycle_driving_s, driving_limit_s,
// driving_remaining_s, weekly_on_duty_s, weekly_limit_s, weekly_remaining_s
// and limit_reason; go-online can refuse HOS_WEEKLY_LIMIT and accept can
// refuse HOS_DRIVING_LIMIT / HOS_WEEKLY_LIMIT. An older server sends none of
// it: the app must behave exactly as before.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Home_options/driving_time_sheet.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';
import 'package:riden_driver_app/services/hos_api.dart';
import 'package:riden_driver_app/services/server_offline_service.dart';

const _h = 3600;

Map<String, dynamic> _old({
  bool onDuty = true,
  int cycle = 6 * _h,
  bool blocked = false,
  bool blockedOnline = false,
  int restElapsed = 0,
  String? canGoOnlineAt,
}) => {
  'on_duty_now': onDuty,
  'cycle_on_duty_s': cycle,
  'limit_s': 14 * _h,
  'remaining_s': 14 * _h - cycle,
  'over_limit': blocked,
  'blocked_from_new_requests': blocked,
  'blocked_from_online': blockedOnline,
  'rest_elapsed_s': restElapsed,
  'required_rest_s': 8 * _h,
  'can_go_online_at': canGoOnlineAt,
};

Map<String, dynamic> _new({
  bool onDuty = true,
  int cycle = 6 * _h,
  int driving = 2 * _h,
  int weekly = 30 * _h,
  bool blocked = false,
  String? reason,
  String? canGoOnlineAt,
}) => {
  ..._old(
    onDuty: onDuty,
    cycle: cycle,
    blocked: blocked,
    canGoOnlineAt: canGoOnlineAt,
  ),
  'cycle_driving_s': driving,
  'driving_limit_s': 13 * _h,
  'driving_remaining_s': 13 * _h - driving,
  'weekly_on_duty_s': weekly,
  'weekly_limit_s': 70 * _h,
  'weekly_remaining_s': 70 * _h - weekly,
  'limit_reason': reason,
};

HosStatus _at(Map<String, dynamic> j, DateTime fetchedAt) {
  final s = HosStatus.fromJson(j);
  return HosStatus(
    onDutyNow: s.onDutyNow,
    cycleOnDutyS: s.cycleOnDutyS,
    limitS: s.limitS,
    remainingS: s.remainingS,
    blockedFromNewRequests: s.blockedFromNewRequests,
    blockedFromOnline: s.blockedFromOnline,
    restElapsedS: s.restElapsedS,
    requiredRestS: s.requiredRestS,
    canGoOnlineAt: s.canGoOnlineAt,
    fetchedAt: fetchedAt,
    cycleDrivingS: s.cycleDrivingS,
    drivingLimitS: s.drivingLimitS,
    drivingRemainingS: s.drivingRemainingS,
    weeklyOnDutyS: s.weeklyOnDutyS,
    weeklyLimitS: s.weeklyLimitS,
    weeklyRemainingS: s.weeklyRemainingS,
    limitReason: s.limitReason,
  );
}

void main() {
  group('HosStatus', () {
    test('an older server: no new clocks, the 14 h clock binds', () {
      final s = HosStatus.fromJson(_old(cycle: 13 * _h));
      expect(s.hasDriving, isFalse);
      expect(s.hasWeekly, isFalse);
      expect(s.cycleDrivingS, isNull);
      expect(s.weeklyOnDutyS, isNull);
      expect(s.limitReason, isNull);
      expect(s.bindingLimit(rideActive: true), HosLimit.onDuty);
      expect(s.remainingOf(HosLimit.onDuty), s.liveRemainingS);
      expect(s.limitOf(HosLimit.onDuty), 14 * _h);
    });

    test('parses the driving and 7-day clocks and the reason', () {
      final s = HosStatus.fromJson(_new(
        cycle: 13 * _h,
        driving: 13 * _h,
        weekly: 50 * _h,
        blocked: true,
        reason: 'driving',
      ));
      expect(s.hasDriving, isTrue);
      expect(s.hasWeekly, isTrue);
      expect(s.cycleDrivingS, 13 * _h);
      expect(s.drivingLimitS, 13 * _h);
      expect(s.drivingRemainingS, 0);
      expect(s.weeklyOnDutyS, 50 * _h);
      expect(s.weeklyLimitS, 70 * _h);
      expect(s.weeklyRemainingS, 20 * _h);
      expect(s.limitReason, HosLimit.driving);
      expect(s.bindingLimit(), HosLimit.driving);
      for (final r in ['on_duty', 'driving', 'weekly', null, 'other']) {
        expect(
          HosStatus.fromJson(_new(reason: r)).limitReason,
          switch (r) {
            'on_duty' => HosLimit.onDuty,
            'driving' => HosLimit.driving,
            'weekly' => HosLimit.weekly,
            _ => null,
          },
        );
      }
    });

    test('a zero limit is ignored (no divide by zero in the bars)', () {
      final s = HosStatus.fromJson({..._new(), 'driving_limit_s': 0});
      expect(s.hasDriving, isFalse);
    });

    test('no reason: the limit closest to running out binds', () {
      // 6 h on duty (8 h left), 2 h driving (11 h left), 30 h week: on duty.
      expect(HosStatus.fromJson(_new()).bindingLimit(), HosLimit.onDuty);
      // 12 h driving of 13 (1 h left) beats 13 h on duty of 14? Tie: on duty.
      expect(
        HosStatus.fromJson(_new(cycle: 13 * _h, driving: 12 * _h))
            .bindingLimit(),
        HosLimit.onDuty,
      );
      expect(
        HosStatus.fromJson(_new(cycle: 10 * _h, driving: 12 * _h))
            .bindingLimit(),
        HosLimit.driving,
      );
      expect(
        HosStatus.fromJson(_new(cycle: 2 * _h, driving: _h, weekly: 69 * _h))
            .bindingLimit(),
        HosLimit.weekly,
      );
    });

    test('driving ticks only while a ride is active; on duty always', () {
      final s = _at(
        _new(cycle: 6 * _h, driving: 2 * _h, weekly: 30 * _h),
        DateTime.now().subtract(const Duration(minutes: 10)),
      );
      expect(s.liveOnDutyS, closeTo(6 * _h + 600, 2));
      expect(s.liveDrivingS(), 2 * _h);
      expect(s.liveDrivingS(rideActive: true), closeTo(2 * _h + 600, 2));
      expect(
        s.liveDrivingRemainingS(rideActive: true),
        closeTo(11 * _h - 600, 2),
      );
      expect(s.liveWeeklyS, closeTo(30 * _h + 600, 2));
      expect(s.liveWeeklyRemainingS, closeTo(40 * _h - 600, 2));
    });

    test('off duty: driving and the week hold the server value', () {
      final s = _at(
        _new(onDuty: false, driving: 3 * _h, weekly: 40 * _h),
        DateTime.now().subtract(const Duration(minutes: 10)),
      );
      expect(s.liveDrivingS(rideActive: true), 3 * _h);
      expect(s.liveWeeklyS, 40 * _h);
    });
  });

  group('the note under the bars', () {
    final now = DateTime(2026, 12, 3, 9, 0);

    test('an older server: the 14 h text, unchanged', () {
      expect(
        hosLimitNote(HosStatus.fromJson(_old(cycle: 14 * _h, blocked: true))),
        '14-hour limit reached — you can finish your current trip, but no '
        'new requests until 8 consecutive hours off duty.',
      );
      final resting = HosStatus.fromJson(_old(
        onDuty: false,
        cycle: 14 * _h,
        blocked: true,
        restElapsed: 2 * _h,
        canGoOnlineAt: DateTime(2026, 12, 3, 17, 5).toUtc().toIso8601String(),
      ));
      expect(
        hosLimitNote(resting),
        '14-hour limit reached — resting 2hrs 00 Mins of 8hrs 00 Mins. '
        'Back online at 17:05.',
      );
      expect(hosLimitNote(HosStatus.fromJson(_old())), isNull);
    });

    test('on_duty reason: the same 14 h text', () {
      expect(
        hosLimitNote(HosStatus.fromJson(
          _new(cycle: 14 * _h, blocked: true, reason: 'on_duty'),
        )),
        startsWith('14-hour limit reached — you can finish'),
      );
    });

    test('driving reason', () {
      expect(
        hosLimitNote(HosStatus.fromJson(
          _new(driving: 13 * _h, blocked: true, reason: 'driving'),
        )),
        '13-hour driving limit reached — no new requests until 8 '
        'consecutive hours off duty.',
      );
    });

    test('weekly reason: with the time it lifts', () {
      final at = DateTime(2026, 12, 3, 21, 30);
      expect(
        hosLimitNote(
          HosStatus.fromJson(_new(
            weekly: 70 * _h,
            blocked: true,
            reason: 'weekly',
            canGoOnlineAt: at.toUtc().toIso8601String(),
          )),
          now: now,
        ),
        '70 hours on duty in the last 7 days — you can go online again at '
        '21:30.',
      );
      // Days away: the day is named.
      expect(
        hosLimitNote(
          HosStatus.fromJson(_new(
            weekly: 70 * _h,
            blocked: true,
            reason: 'weekly',
            canGoOnlineAt:
                DateTime(2026, 12, 5, 8, 15).toUtc().toIso8601String(),
          )),
          now: now,
        ),
        '70 hours on duty in the last 7 days — you can go online again at '
        'Sat 08:15.',
      );
      // No time from the server.
      expect(
        hosLimitNote(HosStatus.fromJson(
          _new(weekly: 70 * _h, blocked: true, reason: 'weekly'),
        )),
        '70 hours on duty in the last 7 days.',
      );
    });

    test('HosApi.when: today, tomorrow, a weekday', () {
      expect(HosApi.when(DateTime(2026, 12, 3, 7, 5), now: now), '07:05');
      expect(HosApi.when(DateTime(2026, 12, 3, 23, 59), now: now), '23:59');
      expect(
        HosApi.when(DateTime(2026, 12, 4, 0, 30), now: now),
        'tomorrow 00:30',
      );
      expect(HosApi.when(DateTime(2026, 12, 8, 6, 0), now: now), 'Tue 06:00');
    });

    test('the policy sentence follows the server limits', () {
      expect(
        hosPolicyRule(HosStatus.fromJson(_old())),
        startsWith('A driver may not drive for more than a maximum of 14 '
            'hours within a 24-hour period'),
      );
      expect(
        hosPolicyRule(HosStatus.fromJson(_new())),
        startsWith('A driver may drive for at most 13 hours and be on duty '
            'for at most 14 hours before taking 8 consecutive hours off '
            'duty, and may be on duty for at most 70 hours in any 7 days.'),
      );
    });
  });

  group('go-online refusal', () {
    String? hhmm(Object? at) => at == null ? null : '17:05';
    String? day(Object? at) => at == null ? null : 'Sat 08:15';

    test('HOS_WEEKLY_LIMIT: the message plus the local time', () {
      final r = GoOnlineRefusal.forbidden(
        '{"detail":{"code":"HOS_WEEKLY_LIMIT","message":"You\'ve reached 70 '
        'hours on duty in the last 7 days. You can go online again at '
        '2026-12-05 14:15 UTC.","can_go_online_at":"2026-12-05T14:15:00Z"}}',
        formatTime: hhmm,
        formatDayTime: day,
      );
      expect(r.code, GoOnlineRefusal.hosWeeklyLimit);
      expect(r.isGate, isFalse); // a snackbar, like HOS_REST_REQUIRED
      expect(
        r.message,
        "You've reached 70 hours on duty in the last 7 days. You can go "
        'online again at Sat 08:15.',
      );
    });

    test('HOS_WEEKLY_LIMIT: no time sentence in the message, or no time', () {
      final r = GoOnlineRefusal.forbidden(
        '{"detail":{"code":"HOS_WEEKLY_LIMIT","message":"Weekly limit.",'
        '"can_go_online_at":"2026-12-05T14:15:00Z"}}',
        formatTime: hhmm,
      );
      expect(r.message, 'Weekly limit. You can go online again at 17:05.');
      final bare = GoOnlineRefusal.forbidden(
        '{"detail":{"code":"HOS_WEEKLY_LIMIT","message":"Weekly limit."}}',
        formatTime: hhmm,
        formatDayTime: day,
      );
      expect(bare.message, 'Weekly limit.');
      final empty = GoOnlineRefusal.forbidden(
        '{"detail":{"code":"HOS_WEEKLY_LIMIT"}}',
      );
      expect(empty.message, "You've reached the weekly on-duty limit.");
    });

    test('HOS_REST_REQUIRED: unchanged', () {
      final r = GoOnlineRefusal.forbidden(
        '{"detail":{"code":"HOS_REST_REQUIRED","message":"Rest first.",'
        '"can_go_online_at":"2026-12-03T23:05:00Z"}}',
        formatTime: hhmm,
        formatDayTime: day,
      );
      expect(r.message, 'Rest first. You can go online at 17:05.');
    });
  });

  group('accept refusal and take-offline titles', () {
    test('HOS codes name the limit; others keep the default', () {
      expect(HosCodes.title('HOS_LIMIT_REACHED'), 'Driving limit reached');
      expect(HosCodes.title('HOS_DRIVING_LIMIT'), 'Driving limit reached');
      expect(HosCodes.title('HOS_WEEKLY_LIMIT'), 'Weekly limit reached');
      expect(HosCodes.title('RIDE_STATE_CHANGED'), isNull);
      expect(HosCodes.title(null), isNull);
      expect(HosCodes.acceptRefusals, {
        'HOS_LIMIT_REACHED',
        'HOS_DRIVING_LIMIT',
        'HOS_WEEKLY_LIMIT',
      });
    });

    test('a weekly take-offline gets its own title', () {
      ServerOfflineNotice n(String reason) => ServerOfflineNotice.fromPayload(
        {'reason': reason, 'message': 'm'},
        ServerOfflineSource.socket,
      );
      expect(n('HOS_LIMIT_REACHED').title, 'Driving limit reached');
      expect(n('HOS_DRIVING_LIMIT').title, 'Driving limit reached');
      expect(n('HOS_WEEKLY_LIMIT').title, 'Weekly limit reached');
    });
  });

  group('DrivingTimeSheet', () {
    setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
    tearDown(() {
      HosApi.statusOverride = null;
      Get.reset();
    });

    Future<void> pump(WidgetTester tester, HosStatus s) async {
      HosApi.statusOverride = () => s;
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (context, child) => GetMaterialApp(
            home: Scaffold(
              body: DrivingTimeSheet(
                onHomePressed: () {},
                onMenuPressed: () {},
                onBackPressed: () {},
                onActionPressed: () {},
                currentActionText: '',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
    }

    testWidgets('an older server: one bar, as before', (tester) async {
      await pump(tester, HosStatus.fromJson(_old(cycle: 6 * _h)));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('On duty today'), findsNothing);
      expect(find.text('Driving today'), findsNothing);
      expect(find.text('This week'), findsNothing);
      expect(find.text('6hrs 00 Mins'), findsOneWidget); // on duty
      expect(find.text('8hrs 00 Mins'), findsOneWidget); // remaining
      await unmount(tester);
    });

    testWidgets('three bars and the driving note', (tester) async {
      await pump(
        tester,
        HosStatus.fromJson(_new(
          onDuty: false,
          cycle: 13 * _h + 30 * 60,
          driving: 13 * _h,
          weekly: 52 * _h,
          blocked: true,
          reason: 'driving',
        )),
      );
      expect(find.byType(LinearProgressIndicator), findsNWidgets(3));
      expect(find.text('On duty today'), findsOneWidget);
      expect(find.text('13h 30m of 14 h'), findsOneWidget);
      expect(find.text('Driving today'), findsOneWidget);
      expect(find.text('13h 00m of 13 h'), findsOneWidget);
      expect(find.text('This week'), findsOneWidget);
      expect(find.text('52h 00m of 70 h'), findsOneWidget);
      // Time Remaining: the driving limit binds, and it is spent.
      expect(find.text('0hrs 00 Mins'), findsOneWidget);
      expect(
        find.text('13-hour driving limit reached — no new requests until 8 '
            'consecutive hours off duty.'),
        findsOneWidget,
      );
      await unmount(tester);
    });
  });
}
