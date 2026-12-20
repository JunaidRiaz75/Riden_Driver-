// The consent sheet (PIPEDA opt-in for voice check-ins) and the Settings
// switch that reopens it. These widgets are flag-agnostic: whether Home offers
// the sheet and whether Settings shows the row is decided at the call sites
// (see voice_flag_gate_test.dart).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Menu/Settings/voice_checkin_setting_row.dart';
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';
import 'package:riden_driver_app/widgets/voice_consent_sheet.dart';

void usePhone(WidgetTester tester, {double w = 390, double h = 844, double dpr = 3}) {
  tester.view.physicalSize = Size(w * dpr, h * dpr);
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
}

Widget app(Widget home, {ThemeData? theme}) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, child) => GetMaterialApp(theme: theme ?? ThemeData.dark(), home: home),
    );

/// Always cleans up what a test left on screen before the "no pending timers"
/// check runs.
void screenTest(String description, Future<void> Function(WidgetTester tester) body) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      Get.closeAllSnackbars();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
  });
}

// ─────────────────────────── consent test plumbing ──────────────────────────

class Reply {
  const Reply(this.status, [this.body = '']);
  final int status;
  final String body;
}

class FakeConsentTransport {
  final List<Object> replies = [];
  final List<({String method, String? body})> calls = [];
  Completer<void>? gate;

  Future<http.Response> call(String method, Uri url, {String? body}) async {
    calls.add((method: method, body: body));
    final g = gate;
    if (g != null) {
      gate = null;
      await g.future;
    }
    final next = replies.removeAt(0);
    if (next is Reply) return http.Response(next.body, next.status);
    throw next;
  }

  int get posts => calls.where((c) => c.method == 'POST').length;
}

String consentBody({bool given = true}) =>
    jsonEncode({
      'given': given,
      'locale': 'en-CA',
      'decided_at': '2026-10-01T12:00:00Z',
      'withdrawn_at': given ? null : '2026-10-01T12:00:00Z',
      'consent_text_version': 'v2',
      'current_text_version': 'v2',
      'needs_reconsent': false,
    });

ArsbVoiceConsentService consentService(FakeConsentTransport t) =>
    ArsbVoiceConsentService.custom(transport: t.call, languageCode: () => 'en');

void main() {
  tearDown(() {
    ArsbVoiceConsentService.I.clear();
    Get.reset();
  });

  // ─────────────────────────── consent sheet ────────────────────────────────
  group('VoiceConsentSheet', () {
    Future<void> openSheet(
      WidgetTester tester,
      ArsbVoiceConsentService svc, {
      bool fromSettings = false,
      void Function(bool?)? onResult,
      Future<bool> Function()? requestMic,
    }) async {
      usePhone(tester);
      await tester.pumpWidget(app(Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                final r = await Get.bottomSheet<bool>(
                  VoiceConsentSheet(
                    service: svc,
                    fromSettings: fromSettings,
                    requestMic: requestMic ?? (() async => true),
                  ),
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                );
                onResult?.call(r);
              },
              child: const Text('open'),
            ),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    final turnOn = find.text('Turn on voice check-ins');

    screenTest('explains what the check-ins do, what is kept, and that it can be turned off', (tester) async {
      await openSheet(tester, consentService(FakeConsentTransport()));
      expect(find.text('Voice safety check-ins'), findsOneWidget);
      expect(find.textContaining('say a word out loud'), findsOneWidget);
      expect(find.textContaining('processed by speech-to-text and AI services'), findsOneWidget);
      expect(find.textContaining('fingerprint (hash) of what you say'), findsOneWidget);
      expect(find.textContaining('lost-item reports, which keep the text'), findsOneWidget);
      expect(find.text('You can turn this off any time in Settings.'), findsOneWidget);
      expect(turnOn, findsOneWidget);
      expect(find.text('No thanks'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('No thanks'));
      await tester.pump();
    });

    screenTest('Turn on records consent on the server, then closes with true', (tester) async {
      final t = FakeConsentTransport()..replies.add(Reply(200, consentBody(given: true)));
      final svc = consentService(t);
      bool? result;
      var done = false;
      await openSheet(tester, svc, onResult: (r) {
        result = r;
        done = true;
      });

      await tester.tap(turnOn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(t.posts, 1);
      expect(jsonDecode(t.calls.single.body!), {'given': true, 'locale': 'en-CA'});
      expect(svc.current.value!.given, isTrue);
      expect(done, isTrue);
      expect(result, isTrue);
      expect(find.text('Voice check-ins are on'), findsOneWidget, reason: 'the confirmation snackbar');
      expect(turnOn, findsNothing, reason: 'the sheet is gone');
    });

    screenTest('if the server cannot record it, nothing is switched on and the driver can retry', (tester) async {
      final t = FakeConsentTransport()
        ..replies.add(const Reply(500, 'boom'))
        ..replies.add(Reply(200, consentBody(given: true)));
      final svc = consentService(t);
      bool? result;
      await openSheet(tester, svc, onResult: (r) => result = r);

      await tester.tap(turnOn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Something went wrong'), findsOneWidget);
      expect(svc.current.value, isNull, reason: 'nothing recorded, nothing assumed');
      expect(turnOn, findsOneWidget, reason: 'the sheet stays up');
      expect(result, isNull);

      await tester.tap(turnOn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(svc.current.value!.given, isTrue);
      expect(result, isTrue);
    });

    screenTest('a network failure shows a friendly message', (tester) async {
      final t = FakeConsentTransport()..replies.add(Exception('offline'));
      await openSheet(tester, consentService(t));
      await tester.tap(turnOn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Check your connection'), findsOneWidget);
      await tester.tap(find.text('No thanks'));
      await tester.pump();
    });

    screenTest('No thanks records a refusal so they are not asked every session', (tester) async {
      final t = FakeConsentTransport()..replies.add(Reply(200, consentBody(given: false)));
      final svc = consentService(t);
      bool? result;
      var done = false;
      await openSheet(tester, svc, onResult: (r) {
        result = r;
        done = true;
      });

      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(jsonDecode(t.calls.single.body!), {'given': false}, reason: 'no locale on a refusal');
      expect(svc.current.value!.given, isFalse);
      expect(svc.current.value!.isDecided, isTrue);
      expect(done, isTrue);
      expect(result, isFalse);
    });

    screenTest('No thanks still closes if the refusal could not be stored', (tester) async {
      final t = FakeConsentTransport()..replies.add(const Reply(500));
      bool? result;
      var done = false;
      await openSheet(tester, consentService(t), onResult: (r) {
        result = r;
        done = true;
      });
      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(done, isTrue);
      expect(result, isFalse);
    });

    screenTest('opened from Settings, "Not now" just cancels (nothing is recorded)', (tester) async {
      final t = FakeConsentTransport();
      bool? result = true;
      var done = false;
      await openSheet(tester, consentService(t), fromSettings: true, onResult: (r) {
        result = r;
        done = true;
      });
      expect(find.text('Not now'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(t.calls, isEmpty);
      expect(done, isTrue);
      expect(result, isNull);
    });

    screenTest('while saving, the button shows progress and the other choice is disabled', (tester) async {
      final gate = Completer<void>();
      final t = FakeConsentTransport()
        ..gate = gate
        ..replies.add(Reply(200, consentBody(given: true)));
      await openSheet(tester, consentService(t));

      await tester.tap(turnOn);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(turnOn, findsNothing, reason: 'the label is replaced by a spinner');

      // A second tap while saving must not send a second request.
      await tester.tap(find.text('No thanks'), warnIfMissed: false);
      await tester.pump();
      expect(t.posts, 1);

      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    });

    screenTest('the microphone permission is requested right after consent is stored, before the sheet closes', (tester) async {
      final order = <String>[];
      final t = FakeConsentTransport()..replies.add(Reply(200, consentBody(given: true)));
      final svc = consentService(t);
      bool? result;
      await openSheet(tester, svc, onResult: (r) => result = r, requestMic: () async {
        order.add('mic (consent stored: ${svc.current.value?.given}, sheet still open: ${result == null})');
        return true;
      });

      await tester.tap(turnOn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(order, ['mic (consent stored: true, sheet still open: true)']);
      expect(result, isTrue);
      expect(find.text('You can turn them off any time in Settings.'), findsOneWidget);
    });

    screenTest('a refused microphone is explained in the confirmation, with the tap-to-confirm way out', (tester) async {
      final t = FakeConsentTransport()..replies.add(Reply(200, consentBody(given: true)));
      await openSheet(tester, consentService(t), requestMic: () async => false);
      await tester.tap(turnOn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Turn the microphone on in Settings'), findsOneWidget);
      expect(find.textContaining('I\'m OK'), findsOneWidget);
    });

    screenTest('no microphone request when consent could not be stored', (tester) async {
      var asked = 0;
      final t = FakeConsentTransport()..replies.add(const Reply(500));
      await openSheet(tester, consentService(t), requestMic: () async {
        asked++;
        return true;
      });
      await tester.tap(turnOn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(asked, 0);
      await tester.tap(find.text('No thanks'));
      await tester.pump();
    });

    screenTest('a mic prompt that throws never blocks the consent', (tester) async {
      final t = FakeConsentTransport()..replies.add(Reply(200, consentBody(given: true)));
      bool? result;
      await openSheet(tester, consentService(t), onResult: (r) => result = r, requestMic: () async => throw StateError('no plugin'));
      await tester.tap(turnOn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(result, isTrue);
    });

    screenTest('dismissing the sheet with the system back gesture records NOTHING', (tester) async {
      final t = FakeConsentTransport();
      final svc = consentService(t);
      bool? result = true;
      var done = false;
      await openSheet(tester, svc, onResult: (r) {
        result = r;
        done = true;
      });

      await tester.binding.handlePopRoute(); // the system back gesture
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(done, isTrue);
      expect(result, isNull);
      expect(t.calls, isEmpty, reason: 'a dismissal is not a refusal and never a withdrawal');
    });

    screenTest('"No thanks" never withdraws consent a driver already gave', (tester) async {
      final t = FakeConsentTransport();
      final svc = consentService(t);
      svc.current.value = VoiceConsent(given: true, locale: 'en-CA', decidedAt: DateTime.utc(2026, 9, 1));
      bool? result = true;
      var done = false;
      await openSheet(tester, svc, onResult: (r) {
        result = r;
        done = true;
      });

      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(t.calls, isEmpty, reason: 'no POST given:false for an opted-in driver');
      expect(svc.current.value!.given, isTrue);
      expect(done, isTrue);
      expect(result, isNull);
    });

    screenTest('re-consent: the new wording is explained, "Not now" keeps their yes, "Turn on" names the version', (tester) async {
      final t = FakeConsentTransport()..replies.add(Reply(200, consentBody(given: true)));
      final svc = consentService(t);
      svc.current.value = VoiceConsent(
        given: true,
        locale: 'en-CA',
        decidedAt: DateTime.utc(2026, 8, 1),
        consentTextVersion: 'v1',
        currentTextVersion: 'v2',
        needsReconsent: true,
      );
      bool? result;
      await openSheet(tester, svc, onResult: (r) => result = r);

      expect(find.textContaining('updated how voice check-ins work'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
      expect(find.text('No thanks'), findsNothing);

      await tester.tap(turnOn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(jsonDecode(t.calls.single.body!), {'given': true, 'locale': 'en-CA', 'consent_text_version': 'v2'});
      expect(result, isTrue);
      expect(svc.current.value!.needsReconsent, isFalse);
    });

    screenTest('re-consent "Not now" closes without a POST (consent stays as it was)', (tester) async {
      final t = FakeConsentTransport();
      final svc = consentService(t);
      svc.current.value = VoiceConsent(
        given: true,
        locale: 'en-CA',
        decidedAt: DateTime.utc(2026, 8, 1),
        currentTextVersion: 'v2',
        needsReconsent: true,
      );
      await openSheet(tester, svc);
      await tester.tap(find.text('Not now'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(t.calls, isEmpty);
      expect(svc.current.value!.given, isTrue);
    });

    screenTest('fits a small phone without overflowing', (tester) async {
      usePhone(tester, w: 320, h: 568, dpr: 2);
      await tester.pumpWidget(app(Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Get.bottomSheet<bool>(
                VoiceConsentSheet(
                  service: consentService(FakeConsentTransport()),
                  requestMic: () async => true,
                ),
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('No thanks'));
      await tester.pump();
    });

    group('promptIfUndecided', () {
      Future<void> boot(WidgetTester tester) async {
        usePhone(tester);
        await tester.pumpWidget(app(const Scaffold(body: Center(child: Text('home')))));
      }

      screenTest('offers the sheet to a driver who has never answered', (tester) async {
        await boot(tester);
        ArsbVoiceConsentService.I.current.value = VoiceConsent.none;
        unawaited(VoiceConsentSheet.promptIfUndecided());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Voice safety check-ins'), findsOneWidget);
        expect(ArsbVoiceConsentService.I.promptedThisSession, isTrue);
        Get.back();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      });

      screenTest('only once per session', (tester) async {
        await boot(tester);
        ArsbVoiceConsentService.I.current.value = VoiceConsent.none;
        unawaited(VoiceConsentSheet.promptIfUndecided());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        Get.back();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        unawaited(VoiceConsentSheet.promptIfUndecided());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Voice safety check-ins'), findsNothing);
      });

      screenTest('never when the driver has already answered, yes or no', (tester) async {
        await boot(tester);
        for (final given in [true, false]) {
          ArsbVoiceConsentService.I.current.value =
              VoiceConsent(given: given, locale: 'en-CA', decidedAt: DateTime.utc(2026, 9, 1));
          unawaited(VoiceConsentSheet.promptIfUndecided());
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('Voice safety check-ins'), findsNothing, reason: 'given=$given');
        }
      });

      screenTest('an opted-in driver whose consent wording changed is asked again', (tester) async {
        await boot(tester);
        ArsbVoiceConsentService.I.current.value = VoiceConsent(
          given: true,
          locale: 'en-CA',
          decidedAt: DateTime.utc(2026, 8, 1),
          currentTextVersion: 'v2',
          needsReconsent: true,
        );
        unawaited(VoiceConsentSheet.promptIfUndecided());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Voice safety check-ins'), findsOneWidget);
        expect(find.textContaining('updated how voice check-ins work'), findsOneWidget);
        Get.back();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      });

      screenTest('never mid-ride, and the driver is asked later instead', (tester) async {
        await boot(tester);
        ArsbVoiceConsentService.I.current.value = VoiceConsent.none;
        unawaited(VoiceConsentSheet.promptIfUndecided(isBusy: () => true));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Voice safety check-ins'), findsNothing);
        expect(ArsbVoiceConsentService.I.promptedThisSession, isFalse);

        unawaited(VoiceConsentSheet.promptIfUndecided(isBusy: () => false));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Voice safety check-ins'), findsOneWidget);
        Get.back();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      });

      screenTest('not when the answer cannot be read', (tester) async {
        await boot(tester);
        // No cached answer; the real transport has no signed-in session here.
        ArsbVoiceConsentService.I.current.value = null;
        unawaited(VoiceConsentSheet.promptIfUndecided());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Voice safety check-ins'), findsNothing);
        expect(ArsbVoiceConsentService.I.promptedThisSession, isFalse);
      });

      screenTest('not on top of another sheet', (tester) async {
        await boot(tester);
        ArsbVoiceConsentService.I.current.value = VoiceConsent.none;
        unawaited(Get.bottomSheet<void>(const SizedBox(height: 100, child: Text('another sheet'))));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        unawaited(VoiceConsentSheet.promptIfUndecided());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Voice safety check-ins'), findsNothing);
        expect(ArsbVoiceConsentService.I.promptedThisSession, isFalse);
        Get.back();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      });
    });
  });

  // ─────────────────────────── settings toggle row ──────────────────────────
  group('VoiceCheckinSettingRow', () {
    Future<void> show(WidgetTester tester, VoiceConsent? consent) async {
      usePhone(tester);
      ArsbVoiceConsentService.I.current.value = consent;
      await tester.pumpWidget(app(const Scaffold(body: Center(child: VoiceCheckinSettingRow()))));
      await tester.pump();
    }

    Switch theSwitch(WidgetTester tester) => tester.widget<Switch>(find.byType(Switch));

    screenTest('shows the label and reflects "on"', (tester) async {
      await show(tester, VoiceConsent(given: true, locale: 'en-CA', decidedAt: DateTime.utc(2026, 9, 1)));
      expect(find.text('Voice safety check-ins'), findsOneWidget);
      expect(find.text('Riden may ask you to say a short word during a ride.'), findsOneWidget);
      expect(theSwitch(tester).value, isTrue);
    });

    screenTest('reflects "off" and "never answered"', (tester) async {
      await show(tester, VoiceConsent(given: false, locale: 'en-CA', decidedAt: DateTime.utc(2026, 9, 1)));
      expect(theSwitch(tester).value, isFalse);
      await show(tester, VoiceConsent.none);
      expect(theSwitch(tester).value, isFalse);
    });

    screenTest('is off while the server\'s answer is unknown', (tester) async {
      await show(tester, null);
      expect(theSwitch(tester).value, isFalse);
    });

    screenTest('follows a change made elsewhere', (tester) async {
      await show(tester, VoiceConsent.none);
      expect(theSwitch(tester).value, isFalse);
      ArsbVoiceConsentService.I.current.value =
          VoiceConsent(given: true, locale: 'en-CA', decidedAt: DateTime.utc(2026, 9, 1));
      await tester.pump();
      expect(theSwitch(tester).value, isTrue);
    });

    screenTest('switching on opens the consent sheet (the explanation comes first)', (tester) async {
      await show(tester, VoiceConsent.none);
      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Turn on voice check-ins'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget, reason: 'opened from Settings');
      expect(ArsbVoiceConsentService.I.current.value!.given, isFalse, reason: 'not on until they confirm');
      await tester.tap(find.text('Not now'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    });
  });
}
