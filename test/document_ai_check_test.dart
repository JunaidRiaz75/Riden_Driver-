// Owner request (2026-12-03): documents are read as soon as they are
// uploaded; when one isn't valid or readable the driver is asked for a
// clear copy, or can "Upload anyway". The check answer may now carry
// `ai: {checked, problems: [{code, field, message}]}`:
// - no `ai` key (older servers) / `checked: false` → exactly as before;
// - problems are listed under the quality messages, Retake first and
//   Upload anyway second, and the upload still carries the qc_token;
// - staff-only codes are never shown; a problem without words gets plain
//   words by code;
// - vehicle documents: the check names the car (`vehicle_id`) and the
//   vehicle upload carries the qc_token too;
// - the app waits long enough for the read (server: docqc 8 s, AI 12 s in
//   parallel) and a timeout is still "no advice, Submit".

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Registration/document_check_confirmation.dart';
import 'package:riden_driver_app/Registration/document_pages_sheet.dart';
import 'package:riden_driver_app/models/document_ai_check.dart';
import 'package:riden_driver_app/models/document_pages.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/services/document_check_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/document_upload.dart';

final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);

const _expired = 'This document expired on Mar 4, 2025. Please upload a current one.';
const _wrongDoc =
    "This doesn't look like your Driver's licence. Check you chose the right document.";
const _glare = "There's glare on the document. Tilt it or turn off the flash.";

Map<String, dynamic> _answer({
  bool passed = true,
  String verdict = 'accept',
  Object? ai,
  bool withAi = true,
}) => {
  'checked': true,
  'passed': passed,
  'verdict': verdict,
  'failures': passed ? [] : [{'code': 'GLARE', 'message': _glare}],
  'warnings': [],
  'message': passed ? null : _glare,
  'reason': null,
  'qc_token': 'tok.ai',
  if (withAi) 'ai': ai,
};

DocumentCheckController _controller(Map<String, dynamic> body) =>
    DocumentCheckController(
      documentType: 'driving_license',
      service: DocumentCheckService(
        send: (_, _) async => http.Response(jsonEncode(body), 200),
      ),
    );

Widget _app(Widget child) => ScreenUtilInit(
  designSize: const Size(390, 844),
  builder: (context, _) => MaterialApp(
    theme: ThemeData.dark(),
    home: Scaffold(body: child),
  ),
);

void main() {
  // ── parsing ───────────────────────────────────────────────────────
  group('parse', () {
    test('no ai key (older server): exactly as before', () {
      final ok = DocumentCheckResult.parse(_answer(withAi: false));
      expect(ok.ai.checked, isFalse);
      expect(ok.ai.problems, isEmpty);
      expect(ok.advisesRetake, isFalse);
      expect(ok.qcToken, 'tok.ai');

      final bad = DocumentCheckResult.parse(
        _answer(passed: false, verdict: 'retake', withAi: false),
      );
      expect(bad.advisesRetake, isTrue);
      expect(bad.qualityAdvisesRetake, isTrue);
      expect(bad.messages, [_glare]);
    });

    test('ai off (checked: false) is ignored, even with problems', () {
      final r = DocumentCheckResult.parse(_answer(ai: {
        'checked': false,
        'problems': [
          {'code': 'EXPIRY_IN_PAST', 'field': 'expiry_date', 'message': _expired},
        ],
      }));
      expect(r.ai.checked, isFalse);
      expect(r.advisesRetake, isFalse);
    });

    test('photo clear + ai problems: advises a retake, token kept', () {
      final r = DocumentCheckResult.parse(_answer(ai: {
        'checked': true,
        'problems': [
          {'code': 'EXPIRY_IN_PAST', 'field': 'expiry_date', 'message': _expired},
          {'code': 'DOCUMENT_TYPE_MISMATCH', 'field': null, 'message': _wrongDoc},
        ],
      }));
      expect(r.qualityAdvisesRetake, isFalse);
      expect(r.advisesRetake, isTrue);
      expect(r.ai.problems.map((p) => p.code), ['EXPIRY_IN_PAST', 'DOCUMENT_TYPE_MISMATCH']);
      expect(r.ai.problems.first.field, 'expiry_date');
      expect(r.ai.problems.first.message, _expired);
      expect(r.ai.problems.last.field, isNull);
      expect(r.qcToken, 'tok.ai');
    });

    test('a server that clears passed for an ai problem alone: verdict decides', () {
      final r = DocumentCheckResult.parse(_answer(passed: false, ai: {
        'checked': true,
        'problems': [{'code': 'NAME_MISMATCH', 'message': 'x'}],
      })..['failures'] = []..['message'] = null);
      expect(r.qualityAdvisesRetake, isFalse);
      expect(r.advisesRetake, isTrue);
    });

    test('staff-only codes dropped; no words → plain words by code', () {
      final p = DocumentAiProblem.parseList([
        {'code': 'LICENCE_FORMAT', 'message': 'staff only'},
        {'code': 'FIELD_UNREADABLE', 'field': 'expiry_date'},
        {'code': '', 'message': 'no code'},
        'junk',
      ]);
      expect(p.map((e) => e.code), ['FIELD_UNREADABLE']);
      expect(p.single.message, DocumentAiProblem.fallbackFor('FIELD_UNREADABLE'));
    });

    test('docqc down, the read found nothing: no advice, token still sent', () {
      final r = DocumentCheckResult.parse({
        'checked': false,
        'passed': null,
        'reason': 'unavailable',
        'advises_retake': false,
        'qc_token': 'tok.read',
        'ai': {'checked': true, 'problems': []},
      });
      expect(r.advisesRetake, isFalse);
      expect(r.qcToken, 'tok.read');
    });

    test('docqc unchecked but the read ran: advice + token', () {
      final r = DocumentCheckResult.parse({
        'checked': false,
        'reason': 'not_configured',
        'qc_token': 'tok.read',
        'ai': {
          'checked': true,
          'problems': [{'code': 'EXPIRY_IN_PAST', 'message': _expired}],
        },
      });
      expect(r.advisesRetake, isTrue);
      expect(r.qcToken, 'tok.read');
    });
  });

  // ── vehicle documents ─────────────────────────────────────────────
  group('vehicle documents', () {
    test('the check names the car; the controller passes it on', () async {
      final req = documentCheckRequest(
        url: Uri.parse('https://api.test/drivers/documents/check'),
        accessToken: 'a',
        documentType: 'vehicle_registration',
        bytes: _jpeg,
        vehicleId: 'veh-7',
      );
      expect(req.fields, {'document_type': 'vehicle_registration', 'vehicle_id': 'veh-7'});
      final plain = documentCheckRequest(
        url: Uri.parse('https://api.test/drivers/documents/check'),
        accessToken: 'a',
        documentType: 'driving_license',
        bytes: _jpeg,
      );
      expect(plain.fields.containsKey('vehicle_id'), isFalse);

      final seen = <String?>[];
      final c = DocumentCheckController(
        documentType: 'vehicle_registration',
        vehicleId: 'veh-7',
        service: DocumentCheckService(
          sendFor: (_, _, v) async {
            seen.add(v);
            return http.Response(jsonEncode(_answer()), 200);
          },
        ),
      );
      await c.run(_jpeg);
      expect(seen, ['veh-7']);
      expect(c.qcToken, 'tok.ai');
      c.dispose();
    });

    test('the vehicle upload carries the qc_token (none when null)', () {
      final url = Uri.parse('https://api.test/driver/vehicle/veh-7/documents/insurance');
      final withToken = vehicleDocumentUploadRequest(
        url: url,
        accessToken: 'a',
        documentType: 'insurance',
        bytes: _jpeg,
        qcToken: 'tok.v',
      );
      expect(withToken.fields['qc_token'], 'tok.v');
      final without = vehicleDocumentUploadRequest(
        url: url,
        accessToken: 'a',
        documentType: 'insurance',
        bytes: _jpeg,
      );
      expect(without.fields.containsKey('qc_token'), isFalse);
    });
  });

  // ── timeout ───────────────────────────────────────────────────────
  group('timeout', () {
    test('the app waits long enough for the read', () {
      expect(
        DocumentCheckService(send: (_, _) async => http.Response('', 200)).timeout,
        greaterThanOrEqualTo(const Duration(seconds: 18)),
      );
    });

    test('timeout: unchecked, no ai, no advice, Submit', () async {
      final svc = DocumentCheckService(
        timeout: const Duration(milliseconds: 20),
        send: (_, _) => Completer<http.Response>().future,
      );
      final r = await svc.check(documentType: 'driving_license', bytes: _jpeg);
      expect(r.checked, isFalse);
      expect(r.reason, 'timeout');
      expect(r.ai.checked, isFalse);
      expect(r.advisesRetake, isFalse);
      expect(r.qcToken, isNull);
    });
  });

  // ── the panel and the sheets ──────────────────────────────────────
  group('ui', () {
    setUp(() => AppTypography.useGoogleFonts = false);
    tearDown(() => AppTypography.useGoogleFonts = true);

    testWidgets('quality messages first, then the ai problems', (tester) async {
      await tester.pumpWidget(_app(DocumentCheckPanel(
        phase: DocumentCheckPhase.done,
        result: DocumentCheckResult.parse(_answer(passed: false, verdict: 'retake', ai: {
          'checked': true,
          'problems': [{'code': 'EXPIRY_IN_PAST', 'message': _expired}],
        })),
      )));
      expect(find.byKey(const Key('doc-check-advice')), findsOneWidget);
      expect(find.text('This photo may be hard to review'), findsOneWidget);
      final glare = tester.getTopLeft(find.text(_glare));
      final expired = tester.getTopLeft(find.text(_expired));
      expect(glare.dy, lessThan(expired.dy));
      expect(find.byKey(const Key('doc-check-ai-problem-0')), findsOneWidget);
    });

    testWidgets('ai problems alone: "Please check this document"', (tester) async {
      await tester.pumpWidget(_app(DocumentCheckPanel(
        phase: DocumentCheckPhase.done,
        result: DocumentCheckResult.parse(_answer(ai: {
          'checked': true,
          'problems': [{'code': 'DOCUMENT_TYPE_MISMATCH', 'message': _wrongDoc}],
        })),
      )));
      expect(find.text('Please check this document'), findsOneWidget);
      expect(find.text('This photo may be hard to review'), findsNothing);
      expect(find.text(_wrongDoc), findsOneWidget);
      expect(find.text(QcIssue.fallbackMessage), findsNothing);
      expect(find.byKey(const Key('doc-check-passed')), findsNothing);
    });

    testWidgets('read ran, nothing found / no ai key: "Photo looks clear"', (tester) async {
      for (final body in [
        _answer(ai: {'checked': true, 'problems': []}),
        _answer(withAi: false),
      ]) {
        await tester.pumpWidget(_app(DocumentCheckPanel(
          phase: DocumentCheckPhase.done,
          result: DocumentCheckResult.parse(body),
        )));
        expect(find.byKey(const Key('doc-check-passed')), findsOneWidget);
        expect(find.byKey(const Key('doc-check-advice')), findsNothing);
      }
    });

    testWidgets('pages sheet: ai problem → Upload anyway submits with the token',
        (tester) async {
      final check = _controller(_answer(ai: {
        'checked': true,
        'problems': [{'code': 'EXPIRY_IN_PAST', 'message': _expired}],
      }));
      addTearDown(check.dispose);
      final sent = <DocumentPagesSubmission>[];
      final queue = [DocumentPage(bytes: _jpeg, name: 'p.jpg')];
      await tester.pumpWidget(_app(DocumentPagesSheet(
        title: 'Upload Insurance',
        documentType: 'insurance',
        rules: const DocumentPageRules(),
        loadThumbnails: false,
        controller: check,
        picker: (_) async => queue.isEmpty ? null : queue.removeAt(0),
        onSubmit: sent.add,
      )));
      await tester.tap(find.byKey(const Key('doc-page-add')));
      await tester.pumpAndSettle();
      expect(find.text(_expired), findsOneWidget);
      expect(find.text('Upload anyway'), findsOneWidget);
      await tester.tap(find.byKey(const Key('doc-pages-submit')));
      await tester.pump();
      expect(sent.single.qcToken, 'tok.ai');
    });

    testWidgets('confirmation sheet: Retake first, Upload anyway second, token sent',
        (tester) async {
      final check = _controller(_answer(ai: {
        'checked': true,
        'problems': [{'code': 'NAME_MISMATCH', 'message': "The name on this document doesn't match your account name."}],
      }));
      addTearDown(check.dispose);
      await check.run(_jpeg);
      final tokens = <String?>[];
      var retakes = 0;
      await tester.pumpWidget(_app(DocumentCheckConfirmation(
        image: File('does-not-matter.jpg'),
        documentType: 'driving_license',
        runCheck: false,
        controller: check,
        onRetake: () => retakes++,
        onSubmit: tokens.add,
      )));
      await tester.pump();
      final retake = tester.getTopLeft(find.text('Retake'));
      final anyway = tester.getTopLeft(find.text('Upload anyway'));
      expect(retake.dy < anyway.dy || retake.dx < anyway.dx, isTrue);
      expect(
        find.text("The name on this document doesn't match your account name."),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Upload anyway'));
      await tester.pump();
      await tester.tap(find.text('Upload anyway'));
      await tester.pump();
      expect(tokens, ['tok.ai']);
      expect(retakes, 0);
    });

    testWidgets('confirmation sheet, older server: Submit, no advice', (tester) async {
      final check = _controller(_answer(withAi: false));
      addTearDown(check.dispose);
      await check.run(_jpeg);
      await tester.pumpWidget(_app(DocumentCheckConfirmation(
        image: File('does-not-matter.jpg'),
        documentType: 'driving_license',
        runCheck: false,
        controller: check,
        onRetake: () {},
        onSubmit: (_) {},
      )));
      await tester.pump();
      expect(find.text('Submit'), findsOneWidget);
      expect(find.text('Upload anyway'), findsNothing);
      expect(find.byKey(const Key('doc-check-advice')), findsNothing);
    });
  });
}
