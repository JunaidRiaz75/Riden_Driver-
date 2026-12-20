import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/services/arsb_voice_consent_service.dart';

/// One canned HTTP answer — or an exception to throw.
class Reply {
  const Reply(this.status, [this.body = '']);
  final int status;
  final String body;
}

class FakeTransport {
  final List<Object> replies = [];
  final List<({String method, Uri url, String? body})> calls = [];

  /// When set, the next call waits for it (to test overlapping requests).
  Completer<void>? gate;

  Future<http.Response> call(String method, Uri url, {String? body}) async {
    calls.add((method: method, url: url, body: body));
    final g = gate;
    if (g != null) {
      gate = null;
      await g.future;
    }
    final next = replies.removeAt(0);
    if (next is Reply) return http.Response(next.body, next.status);
    throw next;
  }

  int get gets => calls.where((c) => c.method == 'GET').length;
  int get posts => calls.where((c) => c.method == 'POST').length;
}

/// The server's real answer shape.
String consentJson({
  bool given = true,
  String locale = 'en-CA',
  String? decidedAt = '2026-10-01T12:00:00Z',
  String? withdrawnAt,
  String? consentVersion = 'v2',
  String? currentVersion = 'v2',
  bool needsReconsent = false,
}) =>
    jsonEncode({
      'given': given,
      'locale': locale,
      'decided_at': decidedAt,
      'withdrawn_at': withdrawnAt,
      'consent_text_version': consentVersion,
      'current_text_version': currentVersion,
      'needs_reconsent': needsReconsent,
    });

ArsbVoiceConsentService build(FakeTransport t, {String language = 'en'}) =>
    ArsbVoiceConsentService.custom(transport: t.call, languageCode: () => language);

void main() {
  group('VoiceConsent.fromJson', () {
    test('reads the server\'s real record', () {
      final c = VoiceConsent.fromJson(jsonDecode(consentJson(locale: 'fr-CA')) as Map<String, dynamic>);
      expect(c.given, isTrue);
      expect(c.locale, 'fr-CA');
      expect(c.decidedAt, DateTime.utc(2026, 10, 1, 12));
      expect(c.consentTextVersion, 'v2');
      expect(c.currentTextVersion, 'v2');
      expect(c.needsReconsent, isFalse);
      expect(c.isDecided, isTrue);
      expect(c.needsPrompt, isFalse);
    });

    test('an opted-in driver is decided, so the sheet is not shown', () {
      // The bug: the app read `recorded_at`, which the server never sends, so
      // even an opted-in driver looked undecided and was asked on every launch.
      final c = VoiceConsent.fromJson({'given': true, 'locale': 'en-CA', 'decided_at': '2026-09-01T00:00:00Z'});
      expect(c.isDecided, isTrue);
      expect(c.needsPrompt, isFalse);
    });

    test('given: true counts as decided even with no timestamp at all', () {
      final c = VoiceConsent.fromJson({'given': true});
      expect(c.isDecided, isTrue);
      expect(c.needsPrompt, isFalse);
    });

    test('decided_at is read, recorded_at is the fallback for older servers', () {
      expect(VoiceConsent.fromJson({'given': false, 'decided_at': '2026-09-01T00:00:00Z'}).isDecided, isTrue);
      expect(VoiceConsent.fromJson({'given': false, 'recorded_at': '2026-09-01T00:00:00Z'}).isDecided, isTrue);
      expect(
        VoiceConsent.fromJson({'given': false, 'decided_at': '2026-09-01T00:00:00Z', 'recorded_at': 'x'}).decidedAt,
        DateTime.utc(2026, 9, 1),
      );
    });

    test('a driver who withdrew has answered', () {
      final c = VoiceConsent.fromJson({'given': false, 'withdrawn_at': '2026-09-02T00:00:00Z'});
      expect(c.isDecided, isTrue);
      expect(c.needsPrompt, isFalse, reason: 'do not nag someone who said no');
    });

    test('never answered: not given, no timestamps -> offer the sheet', () {
      final c = VoiceConsent.fromJson({'given': false, 'decided_at': null, 'withdrawn_at': null});
      expect(c.isDecided, isFalse);
      expect(c.needsPrompt, isTrue);
      expect(VoiceConsent.fromJson({'given': false, 'decided_at': 'garbage'}).isDecided, isFalse);
    });

    test('needs_reconsent offers the sheet again, even to an opted-in driver', () {
      final c = VoiceConsent.fromJson(jsonDecode(
          consentJson(consentVersion: 'v1', currentVersion: 'v2', needsReconsent: true)) as Map<String, dynamic>);
      expect(c.given, isTrue);
      expect(c.isDecided, isTrue);
      expect(c.needsReconsent, isTrue);
      expect(c.needsPrompt, isTrue);
      expect(c.currentTextVersion, 'v2');
    });

    test('only a literal true opts the driver in', () {
      for (final v in [false, null, 'true', 1, 'yes', 0, [], {}]) {
        expect(VoiceConsent.fromJson({'given': v, 'decided_at': 'x'}).given, isFalse, reason: 'given=$v');
      }
    });

    test('locale defaults to en-CA', () {
      expect(VoiceConsent.fromJson({'given': true}).locale, 'en-CA');
      expect(VoiceConsent.fromJson({'given': true, 'locale': '  '}).locale, 'en-CA');
    });

    test('VoiceConsent.none is not opted in and not decided', () {
      expect(VoiceConsent.none.given, isFalse);
      expect(VoiceConsent.none.isDecided, isFalse);
      expect(VoiceConsent.none.needsPrompt, isTrue);
    });
  });

  group('voiceLocaleFor', () {
    test('French devices get fr-CA, everyone else en-CA', () {
      expect(voiceLocaleFor('fr'), 'fr-CA');
      expect(voiceLocaleFor('FR'), 'fr-CA');
      expect(voiceLocaleFor('en'), 'en-CA');
      expect(voiceLocaleFor('pa'), 'en-CA');
      expect(voiceLocaleFor('es'), 'en-CA');
      expect(voiceLocaleFor(''), 'en-CA');
      expect(voiceLocaleFor(null), 'en-CA');
    });
  });

  group('reading the answer', () {
    test('a stored yes is read from the server', () async {
      final t = FakeTransport()..replies.add(Reply(200, consentJson()));
      final svc = build(t);
      final c = await svc.refresh();
      expect(c!.given, isTrue);
      expect(svc.current.value!.given, isTrue);
      expect(t.calls.single.method, 'GET');
      expect(t.calls.single.url.path, '/drivers/me/voice-consent');
    });

    test('a 404 means never asked: not opted in, not decided', () async {
      final t = FakeTransport()..replies.add(const Reply(404, '{"detail":"none"}'));
      final svc = build(t);
      final c = await svc.refresh();
      expect(c!.given, isFalse);
      expect(c.isDecided, isFalse);
      expect(svc.current.value, isNotNull);
    });

    test('a server error or unreadable body leaves the answer unknown', () async {
      for (final reply in <Object>[
        const Reply(500, 'oops'),
        const Reply(200, 'not json'),
        const Reply(200, '[1,2,3]'),
        const Reply(403, ''),
        TimeoutException('slow'),
      ]) {
        final t = FakeTransport()..replies.add(reply);
        final svc = build(t);
        expect(await svc.refresh(), isNull, reason: '$reply');
        expect(svc.current.value, isNull);
      }
    });

    test('concurrent reads share one request', () async {
      final gate = Completer<void>();
      final t = FakeTransport()
        ..gate = gate
        ..replies.add(Reply(200, consentJson()));
      final svc = build(t);
      final a = svc.refresh();
      final b = svc.refresh();
      await pumpEventQueue();
      expect(t.gets, 1, reason: 'the second caller joined the first request');
      gate.complete();
      final results = await Future.wait([a, b]);
      expect(t.gets, 1);
      expect(results.every((c) => c!.given), isTrue);
    });
  });

  group('isOptedIn (what the check-in socket asks)', () {
    test('true only when the server holds a yes', () async {
      final t = FakeTransport()..replies.add(Reply(200, consentJson(given: true)));
      expect(await build(t).isOptedIn(), isTrue);
    });

    test('false when the driver said no', () async {
      final t = FakeTransport()..replies.add(Reply(200, consentJson(given: false)));
      expect(await build(t).isOptedIn(), isFalse);
    });

    test('false when never asked', () async {
      final t = FakeTransport()..replies.add(const Reply(404));
      expect(await build(t).isOptedIn(), isFalse);
    });

    test('fails closed: an unreadable answer is a no', () async {
      final t = FakeTransport()..replies.add(const Reply(500));
      expect(await build(t).isOptedIn(), isFalse);
      final t2 = FakeTransport()..replies.add(Exception('offline'));
      expect(await build(t2).isOptedIn(), isFalse);
    });

    test('is answered from memory once known', () async {
      final t = FakeTransport()..replies.add(Reply(200, consentJson()));
      final svc = build(t);
      expect(await svc.isOptedIn(), isTrue);
      expect(await svc.isOptedIn(), isTrue);
      expect(t.gets, 1);
    });

    test('keeps asking until it gets an answer', () async {
      final t = FakeTransport()
        ..replies.add(const Reply(500))
        ..replies.add(Reply(200, consentJson()));
      final svc = build(t);
      expect(await svc.isOptedIn(), isFalse);
      expect(await svc.isOptedIn(), isTrue);
    });
  });

  group('re-reading per ride and the logout race', () {
    test('fresh: true asks the server again instead of trusting memory', () async {
      final t = FakeTransport()
        ..replies.add(Reply(200, consentJson(given: true)))
        ..replies.add(Reply(200, consentJson(given: false, withdrawnAt: '2026-10-02T00:00:00Z')));
      final svc = build(t);
      expect(await svc.isOptedIn(), isTrue);
      expect(await svc.isOptedIn(), isTrue, reason: 'cached');
      expect(t.gets, 1);

      expect(await svc.isOptedIn(fresh: true), isFalse, reason: 'withdrawn on another device');
      expect(t.gets, 2);
    });

    test('fresh falls back to what was last known when the re-read fails', () async {
      final t = FakeTransport()
        ..replies.add(Reply(200, consentJson(given: true)))
        ..replies.add(const Reply(500));
      final svc = build(t);
      await svc.isOptedIn();
      expect(await svc.isOptedIn(fresh: true), isTrue);
    });

    test('fresh with nothing known and an unreadable answer is "no"', () async {
      final t = FakeTransport()..replies.add(const Reply(500));
      expect(await build(t).isOptedIn(fresh: true), isFalse);
    });

    test('a read still in flight when the driver signs out never lands in the next session', () async {
      final gate = Completer<void>();
      final t = FakeTransport()
        ..gate = gate
        ..replies.add(Reply(200, consentJson(given: true)));
      final svc = build(t);
      final seen = <bool>[];
      svc.changes.listen(seen.add);

      final pending = svc.refresh();
      await pumpEventQueue();
      svc.clear(); // logout while the GET is outstanding
      gate.complete();
      final result = await pending;
      await pumpEventQueue();

      expect(result, isNull);
      expect(svc.current.value, isNull, reason: 'the previous driver\'s yes must not be written');
      expect(seen, isEmpty);
    });

    test('a write that finishes after sign-out is not stored either', () async {
      final gate = Completer<void>();
      final t = FakeTransport()
        ..gate = gate
        ..replies.add(Reply(200, consentJson(given: true)));
      final svc = build(t);
      final pending = svc.setConsent(true);
      await pumpEventQueue();
      svc.clear();
      gate.complete();
      await pending;
      expect(svc.current.value, isNull);
    });
  });

  group('recording the answer', () {
    test('POSTs {given, locale} and stores what the server returns', () async {
      final t = FakeTransport()..replies.add(Reply(200, consentJson(given: true)));
      final svc = build(t);
      final saved = await svc.setConsent(true);

      expect(saved.given, isTrue);
      expect(svc.current.value!.given, isTrue);
      final call = t.calls.single;
      expect(call.method, 'POST');
      expect(call.url.path, '/drivers/me/voice-consent');
      // No version known yet (never read): only given + locale.
      expect(jsonDecode(call.body!), {'given': true, 'locale': 'en-CA'});
    });

    test('agreeing names the wording in force (consent_text_version = current_text_version)', () async {
      final t = FakeTransport()
        ..replies.add(Reply(200, consentJson(given: true, consentVersion: 'v1', currentVersion: 'v2', needsReconsent: true)))
        ..replies.add(Reply(200, consentJson(given: true, consentVersion: 'v2', currentVersion: 'v2')));
      final svc = build(t);
      await svc.refresh();
      expect(svc.current.value!.needsReconsent, isTrue);

      final saved = await svc.setConsent(true);

      expect(jsonDecode(t.calls.last.body!), {'given': true, 'locale': 'en-CA', 'consent_text_version': 'v2'});
      expect(saved.needsReconsent, isFalse, reason: 're-consent is settled');
      expect(svc.current.value!.consentTextVersion, 'v2');
    });

    test('a re-consent that the server still flags is treated as settled for the wording we sent', () async {
      final t = FakeTransport()
        ..replies.add(Reply(200, consentJson(given: true, consentVersion: 'v1', currentVersion: 'v2', needsReconsent: true)))
        ..replies.add(Reply(200, consentJson(given: true, consentVersion: 'v1', currentVersion: 'v2', needsReconsent: true)));
      final svc = build(t);
      await svc.refresh();
      final saved = await svc.setConsent(true);
      expect(saved.needsReconsent, isFalse);
      expect(saved.needsPrompt, isFalse);
    });

    test('withdrawing sends only {given:false} — no locale, no version', () async {
      final t = FakeTransport()
        ..replies.add(Reply(200, consentJson(given: true)))
        ..replies.add(Reply(200, consentJson(given: false, withdrawnAt: '2026-10-02T00:00:00Z')));
      final svc = build(t);
      await svc.refresh();
      await svc.setConsent(false);
      expect(jsonDecode(t.calls.last.body!), {'given': false});
    });

    test('a French device records fr-CA', () async {
      final t = FakeTransport()..replies.add(Reply(200, consentJson(locale: 'fr-CA')));
      await build(t, language: 'fr').setConsent(true);
      expect(jsonDecode(t.calls.single.body!)['locale'], 'fr-CA');
    });

    test('201 Created is accepted too', () async {
      final t = FakeTransport()..replies.add(Reply(201, consentJson()));
      expect((await build(t).setConsent(true)).given, isTrue);
    });

    test('a refusal can be recorded', () async {
      final t = FakeTransport()..replies.add(Reply(200, consentJson(given: false)));
      final svc = build(t);
      final saved = await svc.setConsent(false);
      expect(saved.given, isFalse);
      expect(saved.isDecided, isTrue);
      expect(jsonDecode(t.calls.single.body!), {'given': false}, reason: 'no locale on a withdrawal');
    });

    test('a body that contradicts the accepted answer does not flip it', () async {
      // The POST succeeded, so the answer we sent is the one on record.
      final t = FakeTransport()..replies.add(Reply(200, consentJson(given: false)));
      final saved = await build(t).setConsent(true);
      expect(saved.given, isTrue);
    });

    test('an empty or odd body on success still records the answer', () async {
      for (final body in ['', 'ok', '[]', 'null']) {
        final t = FakeTransport()..replies.add(Reply(200, body));
        final svc = build(t);
        expect((await svc.setConsent(true)).given, isTrue, reason: 'body=$body');
        expect(svc.current.value!.given, isTrue);
      }
    });

    test('a server refusal throws with the server\'s reason and changes nothing', () async {
      final t = FakeTransport()..replies.add(const Reply(403, '{"detail":"Not allowed."}'));
      final svc = build(t);
      await expectLater(
        svc.setConsent(true),
        throwsA(isA<VoiceConsentException>().having((e) => e.message, 'message', 'Not allowed.')),
      );
      expect(svc.current.value, isNull);
    });

    test('a refusal with no reason gets a friendly message', () async {
      final t = FakeTransport()..replies.add(const Reply(500, 'boom'));
      await expectLater(
        build(t).setConsent(true),
        throwsA(isA<VoiceConsentException>()
            .having((e) => e.message, 'message', contains('Something went wrong'))),
      );
    });

    test('a network failure throws and the driver is NOT opted in', () async {
      final t = FakeTransport()..replies.add(Exception('no route'));
      final svc = build(t);
      await expectLater(svc.setConsent(true), throwsA(isA<VoiceConsentException>()));
      expect(svc.current.value, isNull);
      // ...and with nothing recorded, the check-in socket's question is "no".
      final t2 = FakeTransport()..replies.add(const Reply(500));
      expect(await build(t2).isOptedIn(), isFalse);
    });
  });

  group('changes stream (opens / closes the check-in socket)', () {
    test('emits when the opt-in flips, and only then', () async {
      final t = FakeTransport()
        ..replies.add(Reply(200, consentJson(given: true)))
        ..replies.add(Reply(200, consentJson(given: true))) // refresh, unchanged
        ..replies.add(Reply(200, consentJson(given: false)));
      final svc = build(t);
      final seen = <bool>[];
      svc.changes.listen(seen.add);

      await svc.setConsent(true);
      await svc.refresh();
      await svc.setConsent(false);
      await pumpEventQueue();

      expect(seen, [true, false]);
    });

    test('a first read of "no" is not a change', () async {
      final t = FakeTransport()..replies.add(Reply(200, consentJson(given: false)));
      final svc = build(t);
      final seen = <bool>[];
      svc.changes.listen(seen.add);
      await svc.refresh();
      await pumpEventQueue();
      expect(seen, isEmpty);
    });

    test('a first read of "yes" is a change', () async {
      final t = FakeTransport()..replies.add(Reply(200, consentJson(given: true)));
      final svc = build(t);
      final seen = <bool>[];
      svc.changes.listen(seen.add);
      await svc.refresh();
      await pumpEventQueue();
      expect(seen, [true]);
    });
  });

  group('prompting and logout', () {
    test('the sheet is offered at most once per session', () {
      final svc = build(FakeTransport());
      expect(svc.promptedThisSession, isFalse);
      svc.markPrompted();
      expect(svc.promptedThisSession, isTrue);
    });

    test('clear forgets the answer and the prompt, and closes an open channel', () async {
      final t = FakeTransport()..replies.add(Reply(200, consentJson(given: true)));
      final svc = build(t);
      await svc.refresh();
      svc.markPrompted();
      final seen = <bool>[];
      svc.changes.listen(seen.add);

      svc.clear();
      await pumpEventQueue();

      expect(svc.current.value, isNull);
      expect(svc.promptedThisSession, isFalse);
      expect(seen, [false]);
    });

    test('clear with nothing recorded is quiet', () async {
      final svc = build(FakeTransport());
      final seen = <bool>[];
      svc.changes.listen(seen.add);
      svc.clear();
      await pumpEventQueue();
      expect(seen, isEmpty);
    });
  });
}
