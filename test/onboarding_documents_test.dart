// Phase K Item 4 — driver document onboarding (docs/DRIVER_ONBOARDING.md in
// the API repo):
// - the checklist rows → ✅ ⏳ ❌ cards (rejection reason, QC message, buttons);
// - the licence front + back in one card (one slot when the market has no
//   back requirement; inferred for an older server);
// - the instant check: pass / fail / unchecked / timeout / unavailable, and a
//   stale answer dropped;
// - the qc_token sent with the upload of the same bytes;
// - signed thumbnail links: expiry read from the link, a failed thumbnail
//   asks for fresh links;
// - review pushes: refresh the checklist and deep-link to the right card.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Menu/Document/document_checklist.dart';
import 'package:riden_driver_app/Menu/Document/document_expiry_notice.dart';
import 'package:riden_driver_app/Menu/Document/onboarding_document_card.dart';
import 'package:riden_driver_app/Registration/document_check_confirmation.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/services/document_check_service.dart';
import 'package:riden_driver_app/services/driver_activation_push.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/document_upload.dart';

final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
final _png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 9]);

final _now = DateTime(2026, 10, 10, 12);

String _signed(String path, DateTime exp) =>
    '$path?exp=${exp.toUtc().millisecondsSinceEpoch ~/ 1000}&sig=abc';

Map<String, dynamic> _row(
  String key, {
  String? label,
  bool uploaded = true,
  String? status = 'pending',
  String? reason,
  bool? qcPassed,
  List<Map<String, String>> failures = const [],
  String? qcMessage,
  String? group,
  String? slot,
  String? qcType,
  String? thumb,
  String? mime = 'image/jpeg',
}) => {
  'key': key,
  'label': label ?? key,
  'description': null,
  'source': 'standard',
  'uploaded': uploaded,
  'status': uploaded ? status : null,
  'rejection_reason': reason,
  'expiry_date': null,
  'file_url': thumb,
  'thumbnail_url': mime == 'application/pdf' ? null : thumb,
  'mime_type': uploaded ? mime : null,
  'uploaded_at': uploaded ? '2026-10-09T15:04:00' : null,
  'reviewed_at': null,
  'quality_check_passed': qcPassed,
  'quality_check_failures': failures,
  'quality_message': qcMessage,
  'attempt_count': uploaded ? 1 : 0,
  'qc_type': qcType,
  'group': group ?? key,
  'slot': slot,
};

void main() {
  // ── checklist mapping ─────────────────────────────────────────────
  group('checklist mapping', () {
    test('the contract row: links, QC result and grouping survive the parse', () {
      final c = DriverDocumentChecklist.parse({
        'market_assigned': true,
        'documents': [
          {
            ..._row('driving_license',
                label: "Driver's licence",
                status: 'rejected',
                reason: 'Blurry',
                qcPassed: false,
                failures: [{'code': 'BLUR', 'message': 'The photo is blurry. Hold your phone steady and tap to focus.'}],
                qcMessage: 'The photo is blurry. Hold your phone steady and tap to focus.',
                group: 'drivers_licence',
                slot: 'front',
                qcType: 'drivers_licence_front',
                thumb: '/uploads/drivers/driving_license/x.jpg?exp=1&sig=s'),
            'reviewed_at': '2026-10-09T16:10:00',
            'attempt_count': 2,
          },
        ],
      })!;
      final item = OnboardingItem.fromRow(c.documents.single);
      expect(item.group, 'drivers_licence');
      expect(item.slot, 'front');
      expect(item.thumbnailUrl, '/uploads/drivers/driving_license/x.jpg?exp=1&sig=s');
      expect(item.mimeType, 'image/jpeg');
      expect(item.reviewedAt, isNotNull);
      expect(item.attemptCount, 2);
      expect(item.qualityCheckPassed, isFalse);
      expect(item.qualityFailures.single.code, 'BLUR');
      expect(item.state(_now), DocState.needsNewUpload);
      expect(docStateEmoji(item.state(_now)), '❌');
      expect(item.actionLabel(_now), 'Retake');
      // The reviewer's reason leads; the QC message is the fallback.
      expect(OnboardingDocumentCard.statusLine(item, _now)!.$1, 'Blurry');
    });

    test('✅ approved, ⏳ in review, ❌ rejected / requested, ⬜ not uploaded', () {
      DocState st(Map<String, dynamic> r) => OnboardingItem.fromRow(r).state(_now);
      expect(st(_row('a', status: 'approved')), DocState.approved);
      expect(st(_row('a', status: 'pending')), DocState.inReview);
      expect(st(_row('a', status: 'rejected')), DocState.needsNewUpload);
      expect(st({..._row('a'), 'status': 'requested'}), DocState.needsNewUpload);
      expect(st(_row('a', uploaded: false)), DocState.notUploaded);
      expect(st({..._row('a', status: 'approved'), 'expiry_date': '2026-01-01'}),
          DocState.needsNewUpload);
    });

    test('in-review upload stays locked even when QC advises a retake', () {
      final item = OnboardingItem.fromRow(_row('insurance',
          qcPassed: false,
          failures: [{'code': 'GLARE', 'message': "There's glare on the document. Tilt it or turn off the flash."}]));
      expect(item.state(_now), DocState.inReview);
      expect(item.qcAdvisesRetake(_now), isTrue);
      expect(item.actionLabel(_now), isNull);
      expect(item.canUpload(_now), isFalse);
      expect(OnboardingDocumentCard.statusLine(item, _now)!.$1,
          "There's glare on the document. Tilt it or turn off the flash.");
    });

    test('QC null (not checked / borderline) stays read-only while in review', () {
      final item = OnboardingItem.fromRow(_row('insurance'));
      expect(item.qcAdvisesRetake(_now), isFalse);
      expect(item.actionLabel(_now), isNull);
      expect(item.canUpload(_now), isFalse);
      expect(OnboardingDocumentCard.statusLine(item, _now)!.$1, "We're reviewing it");
    });

    test('approved documents are read-only until they near expiry', () {
      final ok = OnboardingItem.fromRow(_row('a', status: 'approved'));
      expect(ok.actionLabel(_now), isNull);
      expect(ok.canUpload(_now), isFalse);
      final soon = OnboardingItem.fromRow(
          {..._row('a', status: 'approved'), 'expiry_date': '2026-10-20'});
      expect(soon.actionLabel(_now), 'Replace');
    });

    test('a PDF has no thumbnail', () {
      final item = OnboardingItem.fromRow(
          _row('a', mime: 'application/pdf', thumb: '/uploads/a.pdf?exp=1&sig=x'));
      expect(item.isPdf, isTrue);
      expect(item.thumbnailUrl, isNull);
    });
  });

  // ── licence grouping ──────────────────────────────────────────────
  group('licence front + back', () {
    test('two slots in one card, front first, other documents on their own', () {
      final cards = OnboardingChecklist.cards([
        _row('driving_license_back', label: "Driver's licence (back)",
            group: 'drivers_licence', slot: 'back', status: 'rejected', reason: 'Cut off'),
        _row('abstract', label: 'Driver abstract', status: 'approved'),
        _row('driving_license', label: "Driver's licence",
            group: 'drivers_licence', slot: 'front', status: 'approved'),
      ]);
      expect(cards.map((c) => c.groupKey), ['drivers_licence', 'abstract']);
      final licence = cards.first;
      expect(licence.isLicence, isTrue);
      expect(licence.label, "Driver's licence");
      expect(licence.slots.map((s) => s.slot), ['front', 'back']);
      expect(licence.multiSlot, isTrue);
      // Worst slot wins: the back needs a new upload.
      expect(licence.state(_now), DocState.needsNewUpload);
      expect(OnboardingCard.slotLabel(licence.slots.last), 'Back');
    });

    test('no back requirement in the market: a single-slot card', () {
      final cards = OnboardingChecklist.cards([
        _row('driving_license', label: "Driver's licence",
            group: 'drivers_licence', slot: 'front'),
      ]);
      expect(cards.single.slots, hasLength(1));
      expect(cards.single.multiSlot, isFalse);
      expect(cards.single.label, "Driver's licence");
    });

    test('an older server without group/slot: paired by key', () {
      final rows = [
        {..._row('driving_license', label: "Driver's licence (front)"), 'group': null},
        {..._row('driving_license_back', label: "Driver's licence (back)"), 'group': null},
      ];
      final cards = OnboardingChecklist.cards(rows);
      expect(cards, hasLength(1));
      expect(cards.single.slots.map((s) => s.slot), ['front', 'back']);
      expect(cards.single.label, "Driver's licence");
    });

    test('docqc type alone also identifies the licence', () {
      final item = OnboardingItem.fromRow(
          {..._row('dl', qcType: 'drivers_licence_back'), 'group': null});
      expect(item.group, 'drivers_licence');
      expect(item.slot, 'back');
    });
  });

  // ── instant check ─────────────────────────────────────────────────
  group('instant check', () {
    Future<DocumentCheckResult> run(
      FutureOr<http.Response> Function() respond, {
      Uint8List? bytes,
      Duration timeout = const Duration(seconds: 2),
      List<String>? calls,
    }) {
      final svc = DocumentCheckService(
        timeout: timeout,
        send: (type, b) async {
          calls?.add(type);
          return respond();
        },
      );
      return svc.check(documentType: 'driving_license', bytes: bytes ?? _jpeg);
    }

    http.Response ok(Map<String, dynamic> body) => http.Response(jsonEncode(body), 200);

    test('pass: no advice, the token kept', () async {
      final r = await run(() => ok({
        'checked': true, 'passed': true, 'verdict': 'accept', 'failures': [],
        'warnings': [], 'message': null, 'reason': null, 'qc_token': 'tok.1',
      }));
      expect(r.checked, isTrue);
      expect(r.advisesRetake, isFalse);
      expect(r.qcToken, 'tok.1');
    });

    test('fail: the specific message first, every failure listed', () async {
      final r = await run(() => ok({
        'checked': true, 'passed': false, 'verdict': 'retake',
        'failures': [
          {'code': 'GLARE', 'message': "There's glare on the document. Tilt it or turn off the flash."},
          {'code': 'DOC_CUT_OFF', 'message': 'Fit all four corners in the frame.'},
        ],
        'warnings': [{'code': 'TOO_BRIGHT', 'message': 'The photo is too bright.'}],
        'message': "There's glare on the document. Tilt it or turn off the flash.",
        'reason': null, 'qc_token': 'tok.2',
      }));
      expect(r.advisesRetake, isTrue);
      expect(r.messages, [
        "There's glare on the document. Tilt it or turn off the flash.",
        'Fit all four corners in the frame.',
      ]);
      expect(r.warnings.single.code, 'TOO_BRIGHT');
      // Still uploadable with the token ("Upload anyway").
      expect(r.qcToken, 'tok.2');
    });

    test('manual_review (borderline) passes', () async {
      final r = await run(() => ok({
        'checked': true, 'passed': true, 'verdict': 'manual_review', 'qc_token': 't',
      }));
      expect(r.advisesRetake, isFalse);
    });

    test('unchecked (not configured): no advice, no token', () async {
      final r = await run(() => ok({
        'checked': false, 'passed': null, 'verdict': null, 'failures': [],
        'warnings': [], 'message': null, 'reason': 'not_configured', 'qc_token': null,
      }));
      expect(r.checked, isFalse);
      expect(r.reason, 'not_configured');
      expect(r.advisesRetake, isFalse);
      expect(r.qcToken, isNull);
    });

    test('timeout: unchecked, the driver uploads normally', () async {
      final r = await run(
        () => Completer<http.Response>().future,
        timeout: const Duration(milliseconds: 20),
      );
      expect(r.checked, isFalse);
      expect(r.reason, 'timeout');
    });

    test('a 5xx or a thrown error: unavailable', () async {
      expect((await run(() => http.Response('boom', 502))).reason, 'unavailable');
      expect((await run(() => throw Exception('offline'))).reason, 'unavailable');
    });

    test('not JPEG / PNG: not sent at all', () async {
      final calls = <String>[];
      final r = await run(() => ok({'checked': true}),
          bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]), calls: calls);
      expect(calls, isEmpty);
      expect(r.checked, isFalse);
    });

    test('controller: a retake drops the older answer; token only when checked', () async {
      final first = Completer<http.Response>();
      final second = Completer<http.Response>();
      var n = 0;
      final c = DocumentCheckController(
        documentType: 'driving_license',
        service: DocumentCheckService(send: (_, _) => (n++ == 0 ? first : second).future),
      );
      final a = c.run(_jpeg);
      expect(c.checking, isTrue);
      final b = c.run(_png);
      second.complete(http.Response(jsonEncode({'checked': true, 'passed': true, 'qc_token': 'new'}), 200));
      await b;
      first.complete(http.Response(jsonEncode({'checked': true, 'passed': false, 'qc_token': 'old'}), 200));
      await a;
      expect(c.phase, DocumentCheckPhase.done);
      expect(c.qcToken, 'new');
      expect(c.advisesRetake, isFalse);
      c.dispose();
    });
  });

  // ── qc_token passing ──────────────────────────────────────────────
  group('upload request', () {
    final url = Uri.parse('https://api.test/drivers/documents');

    test('carries qc_token for the same bytes', () {
      final req = driverDocumentUploadRequest(
        url: url, accessToken: 'a', driverId: 'd1',
        documentType: 'driving_license', bytes: _jpeg, qcToken: 'tok.9',
      );
      expect(req.fields, {
        'driver_id': 'd1', 'document_type': 'driving_license', 'qc_token': 'tok.9',
      });
      expect(req.files.single.field, 'file');
      expect(req.files.single.length, _jpeg.length);
      expect(req.files.single.contentType.mimeType, 'image/jpeg');
      expect(req.headers['Authorization'], 'Bearer a');
    });

    test('without a token (unchecked): no qc_token field', () {
      final req = driverDocumentUploadRequest(
        url: url, accessToken: 'a', driverId: 'd1',
        documentType: 'insurance', bytes: _jpeg, qcToken: null,
      );
      expect(req.fields.containsKey('qc_token'), isFalse);
    });

    test('a PNG is declared as PNG (it used to go out as image/jpeg)', () {
      final req = driverDocumentUploadRequest(
        url: url, accessToken: 'a', driverId: 'd1',
        documentType: 'driving_license_back', bytes: _png,
      );
      expect(req.files.single.contentType.mimeType, 'image/png');
      expect(req.files.single.filename, 'driving_license_back.png');
    });

    test('the check request: file + document_type, nothing else', () {
      final req = documentCheckRequest(
        url: Uri.parse('https://api.test/drivers/documents/check'),
        accessToken: 'a', documentType: 'driving_license', bytes: _jpeg,
      );
      expect(req.fields, {'document_type': 'driving_license'});
      expect(req.files.single.field, 'file');
    });
  });

  // ── thumbnails ────────────────────────────────────────────────────
  group('signed thumbnails', () {
    test('expiry is read from the link; stale shortly before', () {
      final exp = DateTime.utc(2026, 10, 10, 12, 15);
      final item = OnboardingItem.fromRow(_row('a', thumb: _signed('/uploads/a.jpg', exp)));
      expect(item.linksExpireAt, exp);
      expect(OnboardingChecklist.linksStale([item], now: DateTime.utc(2026, 10, 10, 12)), isFalse);
      expect(OnboardingChecklist.linksStale([item], now: DateTime.utc(2026, 10, 10, 12, 14, 45)), isTrue);
      expect(OnboardingItem.signedUrlExpiry('/uploads/public.jpg'), isNull);
    });

    test('the earliest link of a checklist decides', () {
      final a = OnboardingItem.fromRow(_row('a', thumb: _signed('/u/a.jpg', DateTime.utc(2026, 10, 10, 13))));
      final b = OnboardingItem.fromRow(_row('b', thumb: _signed('/u/b.jpg', DateTime.utc(2026, 10, 10, 12, 30))));
      expect(OnboardingChecklist.linksExpireAt([a, b]), DateTime.utc(2026, 10, 10, 12, 30));
    });

    Future<void> pumpCard(WidgetTester tester, Widget card) async {
      AppTypography.useGoogleFonts = false;
      addTearDown(() => AppTypography.useGoogleFonts = true);
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(body: SingleChildScrollView(child: card)),
        ),
      ));
    }

    testWidgets('an expired link (403) asks for fresh links', (tester) async {
      var errors = 0;
      final card = OnboardingChecklist.cards([
        _row('driving_license', group: 'drivers_licence', slot: 'front',
            thumb: _signed('/uploads/x.jpg', DateTime.utc(2020))),
      ]).single;
      await pumpCard(tester, OnboardingDocumentCard(
        card: card, now: _now, onSlotAction: (_) {}, onThumbnailError: () => errors++,
      ));
      // The test binding answers every image request with an error status.
      for (var i = 0; i < 5 && errors == 0; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      expect(errors, greaterThan(0));
    });

    testWidgets('two slots render with their own line and button', (tester) async {
      final tapped = <String>[];
      final card = OnboardingChecklist.cards([
        _row('driving_license', label: "Driver's licence", group: 'drivers_licence',
            slot: 'front', status: 'approved'),
        _row('driving_license_back', group: 'drivers_licence', slot: 'back',
            status: 'rejected', reason: 'The back is cut off.'),
      ]).single;
      await pumpCard(tester, OnboardingDocumentCard(
        card: card, now: _now, loadThumbnails: false, onSlotAction: (i) => tapped.add(i.key),
      ));
      expect(find.text("Driver's licence"), findsOneWidget);
      expect(find.text('Front'), findsOneWidget);
      expect(find.text('Back'), findsOneWidget);
      expect(find.text('The back is cut off.'), findsOneWidget);
      expect(find.byKey(const Key('onboarding-slot-action-driving_license')), findsNothing);
      await tester.tap(find.byKey(const Key('onboarding-slot-action-driving_license_back')));
      expect(tapped, ['driving_license_back']);
    });

    testWidgets('the check panel: advice with Upload anyway; nothing when unchecked',
        (tester) async {
      AppTypography.useGoogleFonts = false;
      addTearDown(() => AppTypography.useGoogleFonts = true);
      Future<void> pump(DocumentCheckPhase phase, DocumentCheckResult? r) =>
          tester.pumpWidget(ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (context, child) => MaterialApp(
              home: Scaffold(body: DocumentCheckPanel(phase: phase, result: r)),
            ),
          ));
      await pump(DocumentCheckPhase.checking, null);
      expect(find.byKey(const Key('doc-check-checking')), findsOneWidget);
      await pump(DocumentCheckPhase.done, DocumentCheckResult.parse({
        'checked': true, 'passed': false,
        'failures': [{'code': 'BLUR', 'message': 'The photo is blurry.'}],
        'message': 'The photo is blurry.',
      }));
      expect(find.byKey(const Key('doc-check-advice')), findsOneWidget);
      expect(find.text('The photo is blurry.'), findsOneWidget);
      await pump(DocumentCheckPhase.done, DocumentCheckResult.unchecked('timeout'));
      expect(find.byKey(const Key('doc-check-advice')), findsNothing);
      expect(find.byKey(const Key('doc-check-passed')), findsNothing);
    });
  });

  // ── pushes ────────────────────────────────────────────────────────
  group('review pushes → checklist refresh + the right card', () {
    final origBusy = DriverActivationPush.isBusy;
    final origNotice = DriverActivationPush.showNotice;
    final origRefresh = DriverActivationPush.refreshStatus;
    late List<String> opened;
    late List<DocumentExpiryNotice> notices;
    late int signals;
    void onSignal() => signals++;

    setUp(() {
      opened = [];
      notices = [];
      signals = 0;
      DriverActivationPush.isBusy = () => false;
      DriverActivationPush.showNotice = notices.add;
      DriverActivationPush.refreshStatus = () async {};
      DriverActivationPush.openStatusHook = () {
        opened.add('status');
        return true;
      };
      DriverActivationPush.openDocumentsHook = () {
        opened.add('documents');
        return true;
      };
      DriverActivationPush.openDocumentCardHook = (key, vid) {
        opened.add('card:$key:${vid ?? '-'}');
        return true;
      };
      DriverActivationPush.openVehicleSettingsHook = (vid) {
        opened.add('vehicle:${vid ?? '-'}');
        return true;
      };
      DocumentChecklistSignal.changes.addListener(onSignal);
      NotificationRouter.dispatchPending();
    });
    tearDown(() {
      DocumentChecklistSignal.changes.removeListener(onSignal);
      DriverActivationPush.isBusy = origBusy;
      DriverActivationPush.showNotice = origNotice;
      DriverActivationPush.refreshStatus = origRefresh;
      DriverActivationPush.openStatusHook = null;
      DriverActivationPush.openDocumentsHook = null;
      DriverActivationPush.openDocumentCardHook = null;
      DriverActivationPush.openVehicleSettingsHook = null;
    });

    RemoteMessage push(Map<String, dynamic> data) => RemoteMessage(data: data);

    test('document approved: Documents at that card, checklist refreshed', () {
      NotificationRouter.handle(
        push({'type': 'driver_document_approved', 'document_type': 'driving_license_back', 'scope': 'driver'}),
        opened: true,
      );
      expect(opened, ['card:driving_license_back:-']);
      expect(signals, 1);
    });

    test('vehicle document rejected: the vehicle\'s card', () {
      NotificationRouter.handle(
        push({
          'type': 'driver_document_rejected', 'action': 'document_rejected',
          'document_type': 'insurance', 'scope': 'vehicle', 'vehicle_id': 'v9',
        }),
        opened: true,
      );
      expect(opened, ['card:insurance:v9']);
    });

    test('car photo approved / rejected: Vehicle Settings; the old action-only payload too', () {
      NotificationRouter.handle(
        push({'type': 'vehicle_photo_rejected', 'action': 'vehicle_photo_rejected', 'vehicle_id': 'v1'}),
        opened: true,
      );
      expect(NotificationRouter.openFromData(
          {'action': 'vehicle_photo_approved', 'vehicle_id': 'v2'}), isTrue);
      expect(opened, ['vehicle:v1', 'vehicle:v2']);
      expect(signals, 2);
    });

    test('foreground: a notice whose Open goes to the card', () {
      NotificationRouter.handle(push({'type': 'driver_document_rejected', 'document_type': 'driving_license'}));
      expect(opened, isEmpty);
      final n = notices.single;
      expect(n.title, 'Document needs a new upload');
      n.onOpen!();
      expect(opened, ['card:driving_license:-']);
    });

    test('vehicle approved / activated still open the status screen', () {
      for (final t in ['vehicle_approved', 'driver_activated']) {
        NotificationRouter.handle(push({'type': t}), opened: true);
      }
      expect(opened, ['status', 'status']);
      expect(signals, 2);
    });
  });

  // ── activation status (Phase K fields) ────────────────────────────
  group('activation status: onboarding fields', () {
    test('parsed when sent', () {
      final s = DriverActivationStatus.parse({
        'verification_status': 'under_review',
        'can_go_online': false,
        'steps': [],
        'next_step': 'documents',
        'onboarding_status': 'incomplete',
        'onboarding_step': 'documents',
        'onboarding_started_at': '2026-10-09T15:02:11+00:00',
        'onboarding_completed_at': null,
        'first_ride_completed_at': null,
        'photo_check': null,
      })!;
      expect(s.onboardingStatus, 'incomplete');
      expect(s.onboardingStep, 'documents');
      expect(s.onboardingStartedAt, isNotNull);
      expect(s.photoCheck, isNull);
      expect(s.onboardingHeadline, 'A few things left to finish');
    });

    test('derived for an older server', () {
      final waiting = DriverActivationStatus.parse({
        'verification_status': 'under_review', 'can_go_online': false,
        'steps': [{'key': 'documents', 'label': 'Documents', 'done': false, 'state': 'pending'}],
      })!;
      expect(waiting.effectiveOnboardingStatus, 'under_review');
      final todo = DriverActivationStatus.parse({
        'verification_status': 'pending', 'can_go_online': false,
        'steps': [{'key': 'documents', 'label': 'Documents', 'done': false, 'state': 'action_needed'}],
      })!;
      expect(todo.effectiveOnboardingStatus, 'incomplete');
    });

    test('a photo lock names itself', () {
      final s = DriverActivationStatus.parse({
        'verification_status': 'verified', 'can_go_online': false, 'steps': [],
        'next_step': 'photo_check', 'photo_check': 'selfie_required',
        'onboarding_status': 'approved',
      })!;
      expect(s.photoCheck, 'selfie_required');
      expect(s.onboardingHeadline, 'A quick photo check is needed');
    });
  });
}
