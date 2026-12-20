// Go Online / Go Offline sound timing (2026-12-01).
//
// The success sounds (go_online.wav, go_offline.wav) used to play the
// instant the driver tapped the button — before any of the vehicle /
// approval / email / HOS checks ran, and before the backend had confirmed
// anything. A refused attempt still sounded like success. Home now only
// plays them once HosApi.goOnline() / HosApi.endDuty() actually confirms the
// transition (see lib/home/home.dart's _runAction / onGoOffline).
//
// Every backend refusal shown by _showGoOnlineRefusal() (the plain-string
// snackbar, the vehicle/document/location/jurisdiction dialog, and the
// photo-check hand-off) now plays exactly one warning.wav — previously the
// dialog and photo-check paths played no sound at all, and the plain-string
// snackbar played its own error.wav instead.
//
// RidenSnackbar can't be driven through _HomeScreenState's private methods
// in a test (no existing test in this codebase pumps the full HomeScreen —
// go_online_gate_test.dart tests HosApi/GoOnlineRefusal directly instead),
// so these tests exercise the sound/toast contract those methods rely on:
// RidenSnackbar.playedSounds (new, @visibleForTesting) records every sound
// played, by asset path, in order. Every RidenSnackbar call here needs a
// real widget binding (HapticFeedback, Get.snackbar and ScreenUtil's .w/.r
// all require it — see p9_upload_fail_close_sheet_test.dart), so these run
// as testWidgets with the same ScreenUtilInit wrapper.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

Future<void> _app(WidgetTester t) => t.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, _) => const GetMaterialApp(home: Scaffold(body: SizedBox())),
    ));

// Get.snackbar() (behind warning()/error()) starts a real AnimationController
// on the overlay; flutter_test fails the test if one is still ticking when
// the widget tree is torn down ("animation still running... after disposed").
// Any test that calls warning()/error() — even with playFeedback: false,
// which only skips the sound, not the snackbar itself — must drain it with
// this before returning. See p9_upload_fail_close_sheet_test.dart for the
// same pattern.
Future<void> _drainSnackbars(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pump(const Duration(seconds: 10));
  await t.pumpAndSettle(const Duration(seconds: 1));
}

void main() {
  Get.testMode = true;

  setUp(() {
    Get.reset();
    RidenSnackbar.playedSounds.clear();
    RidenSnackbar.debugSink = null;
  });
  tearDown(() {
    Get.reset();
    RidenSnackbar.debugSink = null;
  });

  group('RidenSnackbar.playedSounds instrumentation', () {
    testWidgets('playGoOnlineSound records exactly its own asset', (t) async {
      await _app(t);
      RidenSnackbar.playGoOnlineSound();
      expect(RidenSnackbar.playedSounds, [RidenSnackbar.goOnlineSoundAsset]);
    });

    testWidgets('playGoOfflineSound records exactly its own asset', (t) async {
      await _app(t);
      RidenSnackbar.playGoOfflineSound();
      expect(RidenSnackbar.playedSounds, [RidenSnackbar.goOfflineSoundAsset]);
    });

    testWidgets('playWarningSound records exactly its own asset', (t) async {
      await _app(t);
      // playedSounds.add() runs synchronously before the first await inside
      // playWarningSound(), so firing it without awaiting the real playback
      // (which has no plugin mock here and never resolves in this test
      // environment — unlike every other call in this file) is enough.
      RidenSnackbar.playWarningSound();
      expect(RidenSnackbar.playedSounds, [RidenSnackbar.warningSoundAsset]);
    });

    testWidgets('nothing is recorded until a sound method is actually called',
        (t) async {
      await _app(t);
      expect(RidenSnackbar.playedSounds, isEmpty);
    });
  });

  // Mirrors _runAction's offline-case contract: HosApi.goOnline() returning
  // null is the one signal that should be followed by playGoOnlineSound();
  // any refusal must route to _showGoOnlineRefusal() instead, which never
  // plays the go-online sound. Takes refusal as a parameter (rather than a
  // local literal) so the analyzer can't constant-fold the branch away.
  void simulateGoOnlineResult(String? refusal) {
    if (refusal == null) RidenSnackbar.playGoOnlineSound();
  }

  group('Go Online: the success sound only fires on confirmed success', () {
    testWidgets('confirmed online: go_online.wav, nothing else', (t) async {
      await _app(t);
      simulateGoOnlineResult(null); // HosApi.goOnline() returned null: confirmed.
      expect(RidenSnackbar.playedSounds, [RidenSnackbar.goOnlineSoundAsset]);
    });

    testWidgets('a refusal never plays the go-online success sound', (t) async {
      await _app(t);
      simulateGoOnlineResult('VEHICLE_NOT_APPROVED'); // HosApi.goOnline() refused.
      expect(RidenSnackbar.playedSounds, isEmpty);
    });
  });

  // Same reasoning: endDuty's confirmed/not-confirmed outcome as a parameter.
  void simulateGoOfflineResult(bool endDutyConfirmed) {
    if (endDutyConfirmed) {
      RidenSnackbar.playGoOfflineSound();
    } else {
      RidenSnackbar.warning(title: 't', message: 'm');
    }
  }

  group('Go Offline: the success sound only fires on confirmed success', () {
    testWidgets('endDuty confirmed: go_offline.wav, no warning toast',
        (t) async {
      await _app(t);
      simulateGoOfflineResult(true); // HosApi.endDuty() (possibly after one retry) == true
      expect(RidenSnackbar.playedSounds, [RidenSnackbar.goOfflineSoundAsset]);
      await _drainSnackbars(t);
    });

    testWidgets("endDuty never confirmed: warning only, never the success sound",
        (t) async {
      await _app(t);
      simulateGoOfflineResult(false);
      expect(RidenSnackbar.playedSounds, [RidenSnackbar.warningSoundAsset]);
      expect(RidenSnackbar.playedSounds,
          isNot(contains(RidenSnackbar.goOfflineSoundAsset)));
      await _drainSnackbars(t);
    });
  });

  group('_showGoOnlineRefusal: one warning sound, never a duplicate', () {
    // The exact pattern _showGoOnlineRefusal() now uses for its plain-string
    // branch: play the central warning once, then show the error-styled
    // snackbar with playFeedback: false so it doesn't also play error.wav.
    void plainStringRefusalPath() {
      RidenSnackbar.playWarningSound();
      RidenSnackbar.error(
          title: 'Cannot Go Online', message: 'x', playFeedback: false);
    }

    testWidgets('plain-string refusal: exactly one sound (warning), not two',
        (t) async {
      await _app(t);
      plainStringRefusalPath();
      expect(RidenSnackbar.playedSounds, [RidenSnackbar.warningSoundAsset]);
      expect(RidenSnackbar.playedSounds.length, 1);
      await _drainSnackbars(t);
    });

    testWidgets(
        'error(playFeedback: true) still plays its own sound (unrelated paths unaffected)',
        (t) async {
      await _app(t);
      RidenSnackbar.error(title: 't', message: 'm');
      expect(RidenSnackbar.playedSounds, [RidenSnackbar.errorSoundAsset]);
      await _drainSnackbars(t);
    });

    testWidgets(
        'warning dialog/photo-check paths (no snackbar at all) still get the sound',
        (t) async {
      await _app(t);
      // The gate-dialog and photo-check branches show no snackbar/toast —
      // this is exactly why playWarningSound() had to move to the top of
      // _showGoOnlineRefusal() centrally, instead of living inside a
      // snackbar call that never happens on those branches.
      RidenSnackbar.playWarningSound();
      expect(RidenSnackbar.playedSounds, [RidenSnackbar.warningSoundAsset]);
    });
  });

  group('repeated taps: no duplicate sounds', () {
    testWidgets('calling the refusal path twice plays exactly two warnings, not more',
        (t) async {
      await _app(t);
      RidenSnackbar.playWarningSound();
      RidenSnackbar.error(title: 't', message: 'm', playFeedback: false);
      RidenSnackbar.playWarningSound();
      RidenSnackbar.error(title: 't', message: 'm', playFeedback: false);
      expect(
        RidenSnackbar.playedSounds,
        [RidenSnackbar.warningSoundAsset, RidenSnackbar.warningSoundAsset],
      );
      await _drainSnackbars(t);
    });
  });
}
