// Owner request (2026-11-29): more pages in every document, a driver's
// licence asks for Front and Back, upload from Files too, the profile photo
// can come later, and the approved licence number shows on the profile.
// - checklist rows with / without the new fields (pages, sides, max_pages,
//   accepts_pdf) → safe fallbacks for the current API;
// - the draft: sides first, extras after, limits, what blocks Submit;
// - the upload requests: page 1 as `file`, repeated `pages`, one
//   `page_labels` per page only when sides are named, PDF types;
// - file checks: 10 MB, PDF only where allowed;
// - the pages sheet: Front + Back + an extra page, one Submit, page 1's
//   qc_token; blocked until every side is there;
// - the profile-photo answer (applied at once vs review) and the licence
//   number.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Menu/Document/document_checklist.dart';
import 'package:riden_driver_app/Registration/document_guideline_sheet.dart';
import 'package:riden_driver_app/Registration/document_pages_sheet.dart';
import 'package:riden_driver_app/models/document_pages.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/services/document_check_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/document_upload.dart';
import 'package:riden_driver_app/utils/profile_photo_update.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
final _jpeg2 = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 5, 6]);
final _png = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  9,
]);
final _pdf = Uint8List.fromList(utf8.encode('%PDF-1.7\n...'));

DocumentPage _page(Uint8List b, [String name = 'p.jpg']) =>
    DocumentPage(bytes: b, name: name);

/// The multipart body as text (labels and filenames are ASCII).
Future<String> _body(http.MultipartRequest r) async =>
    latin1.decode(await r.finalize().toBytes());

class _Toast implements Exception {
  _Toast(this.message);
  final String message;
}

void main() {
  // ── checklist rows ────────────────────────────────────────────────
  group('checklist rows', () {
    test('the current API (no new fields): one page from file_url, no sides, '
        '10 pages, PDF unless photo-only', () {
      final row = {
        'key': 'insurance',
        'label': 'Insurance',
        'uploaded': true,
        'file_url': '/uploads/a.jpg?exp=1',
        'thumbnail_url': '/uploads/a.jpg?exp=1',
        'mime_type': 'image/jpeg',
      };
      final pages = DocumentPageInfo.listFrom(row);
      expect(pages, hasLength(1));
      expect(pages.single.url, '/uploads/a.jpg?exp=1');
      final rules = DocumentPageRules.fromRow(row);
      expect(rules.sides, isEmpty);
      expect(rules.maxPages, 10);
      expect(rules.acceptsPdf, isTrue);
      expect(
        DocumentPageRules.fromRow({...row, 'is_image': true}).acceptsPdf,
        isFalse,
      );
      expect(
        DocumentPageInfo.listFrom({'key': 'x', 'uploaded': false}),
        isEmpty,
      );
    });

    test('the new fields: every page, sides, limit, accepts_pdf', () {
      final row = {
        'key': 'mb_licence',
        'uploaded': true,
        'file_url': '/u/1.jpg',
        'pages': [
          {
            'url': '/u/1.jpg',
            'thumbnail_url': '/u/1.jpg',
            'mime_type': 'image/jpeg',
            'label': 'Front',
          },
          {
            'url': '/u/2.pdf',
            'thumbnail_url': null,
            'mime_type': 'application/pdf',
            'label': null,
          },
        ],
        'page_count': 2,
        'sides': ['Front', 'Back'],
        'missing_sides': ['Back'],
        'max_pages': 4,
        'accepts_pdf': false,
        'is_image': false,
      };
      final pages = DocumentPageInfo.listFrom(row);
      expect(pages.map((p) => p.label), ['Front', null]);
      expect(pages[1].isPdf, isTrue);
      final rules = DocumentPageRules.fromRow(row);
      expect(rules.sides, ['Front', 'Back']);
      expect(rules.maxPages, 4);
      expect(
        rules.acceptsPdf,
        isFalse,
        reason: 'accepts_pdf wins over is_image',
      );
      expect(rules.fileExtensions, ['jpg', 'jpeg', 'png']);
    });

    test(
      'the checklist parser keeps the new fields; the item carries them',
      () {
        final parsed = DriverDocumentChecklist.parse({
          'documents': [
            {
              'key': 'mb_licence',
              'label': "Driver's licence",
              'uploaded': true,
              'status': 'pending',
              'file_url': '/u/1.jpg',
              'pages': [
                {'url': '/u/1.jpg'},
                {'url': '/u/2.jpg'},
              ],
              'sides': ['Front', 'Back'],
              'missing_sides': ['Back'],
              'max_pages': 10,
              'accepts_pdf': true,
            },
            {'key': 'insurance', 'label': 'Insurance', 'uploaded': false},
          ],
        })!;
        final licence = parsed.documents.first;
        expect(licence['sides'], ['Front', 'Back']);
        expect((licence['pages'] as List), hasLength(2));
        expect(parsed.documents[1].containsKey('pages'), isFalse);

        final item = OnboardingItem.fromRow(licence);
        expect(item.pages, hasLength(2));
        expect(item.pageRules.sides, ['Front', 'Back']);
        expect(item.missingSides, ['Back']);
        // Regrouped (an older server's `<key>_back` pairing) keeps them.
        final card = OnboardingChecklist.cards(parsed.documents).first;
        expect(card.slots.single.pages, hasLength(2));
      },
    );

    test('max_pages is never below the sides it asks for', () {
      expect(
        DocumentPageRules.fromRow({
          'sides': ['Front', 'Back'],
          'max_pages': 1,
        }).maxPages,
        2,
      );
      expect(DocumentPageRules.fromRow({'max_pages': 0}).maxPages, 1);
    });
  });

  // ── the draft ─────────────────────────────────────────────────────
  group('pages draft', () {
    const licence = DocumentPageRules(sides: ['Front', 'Back'], maxPages: 3);

    test('Front and Back must both be there; extras after them', () {
      final d = DocumentPagesDraft(licence);
      expect(d.canSubmit, isFalse);
      expect(d.blocker, 'Add the Front and Back of the document.');
      d.setSide(1, _page(_jpeg2));
      expect(d.blocker, 'Add the Front too.');
      expect(
        d.first!.bytes,
        _jpeg2,
        reason: 'Back is page 1 until Front is added',
      );
      d.setSide(0, _page(_jpeg));
      expect(d.canSubmit, isTrue);
      expect(d.addExtra(_page(_pdf, 'policy.pdf')), isTrue);
      expect(d.canAddPage, isFalse, reason: 'limit of 3 reached');
      expect(d.addExtra(_page(_png)), isFalse);
      expect(d.pages.map((p) => p.bytes), [_jpeg, _jpeg2, _pdf]);
      expect(d.labels, ['Front', 'Back', '']);
      d.clearSide(1);
      expect(d.missingSides, ['Back']);
      expect(d.canSubmit, isFalse);
    });

    test('no sides: any pages, no labels sent', () {
      final d = DocumentPagesDraft(const DocumentPageRules());
      expect(d.blocker, 'Add at least one page.');
      d.addExtra(_page(_jpeg));
      d.addExtra(_page(_png));
      expect(d.canSubmit, isTrue);
      expect(d.labels, isNull);
      d.removeExtra(0);
      expect(d.pages.single.bytes, _png);
    });

    test(
      'file checks: 10 MB, PDF only where allowed, images only otherwise',
      () {
        expect(documentPageProblem(_jpeg, acceptsPdf: false), isNull);
        expect(documentPageProblem(_pdf, acceptsPdf: true), isNull);
        expect(
          documentPageProblem(_pdf, acceptsPdf: false),
          contains('needs a photo'),
        );
        expect(
          documentPageProblem(
            Uint8List.fromList([1, 2, 3, 4]),
            acceptsPdf: true,
          ),
          'Please choose a JPG, PNG or PDF file.',
        );
        final big = Uint8List(maxDocumentPageBytes + 1)..setAll(0, _jpeg);
        expect(
          documentPageProblem(big, acceptsPdf: true),
          contains('over 10 MB'),
        );
        expect(documentPageProblem(Uint8List(0), acceptsPdf: true), isNotNull);
      },
    );
  });

  // ── requests ──────────────────────────────────────────────────────
  group('upload requests', () {
    final url = Uri.parse('https://api.test/drivers/documents');

    test('one page: exactly as before (file only, no pages, no labels)', () {
      final req = driverDocumentUploadRequest(
        url: url,
        accessToken: 'a',
        driverId: 'd1',
        documentType: 'insurance',
        bytes: _jpeg,
      );
      expect(req.files.single.field, 'file');
    });

    test(
      'Front + Back + a PDF page: file, pages, one label per page',
      () async {
        final req = driverDocumentUploadRequest(
          url: url,
          accessToken: 'a',
          driverId: 'd1',
          documentType: 'mb_licence',
          bytes: _jpeg,
          qcToken: 'tok.1',
          extraPages: [_png, _pdf],
          pageLabels: ['Front', 'Back', ''],
        );
        expect(req.fields['qc_token'], 'tok.1');
        final files = req.files.where((f) => f.filename != null).toList();
        expect(files.map((f) => f.field), ['file', 'pages', 'pages']);
        expect(files.map((f) => f.filename), [
          'mb_licence.jpg',
          'mb_licence_p2.png',
          'mb_licence_p3.pdf',
        ]);
        expect(files.map((f) => f.contentType.mimeType), [
          'image/jpeg',
          'image/png',
          'application/pdf',
        ]);
        final labels = req.files
            .where((f) => f.field == 'page_labels')
            .toList();
        expect(labels, hasLength(3));
        expect(
          labels.every((l) => l.filename == null),
          isTrue,
          reason: 'filename-less parts are read as form fields',
        );
        final body = await _body(req);
        expect('name="page_labels"'.allMatches(body).length, 3);
        expect(body, contains('name="page_labels"\r\n\r\nFront\r\n'));
        expect(body, contains('name="page_labels"\r\n\r\nBack\r\n'));
      },
    );

    test('a PDF as page 1 is declared as a PDF', () {
      final req = driverDocumentUploadRequest(
        url: url,
        accessToken: 'a',
        driverId: 'd1',
        documentType: 'insurance',
        bytes: _pdf,
      );
      expect(req.files.single.contentType.mimeType, 'application/pdf');
      expect(req.files.single.filename, 'insurance.pdf');
    });

    test('vehicle: same pages and labels, no driver_id / qc_token', () {
      final req = vehicleDocumentUploadRequest(
        url: Uri.parse(
          'https://api.test/driver/vehicle/v1/documents/insurance',
        ),
        accessToken: 'a',
        documentType: 'insurance',
        bytes: _jpeg,
        extraPages: [_jpeg2],
      );
      expect(req.fields, isEmpty);
      expect(req.files.map((f) => f.field), ['file', 'pages']);
      expect(req.headers['Authorization'], 'Bearer a');
    });
  });

  // ── the sheet ─────────────────────────────────────────────────────
  group('pages sheet', () {
    late List<String> toasts;
    setUp(() {
      toasts = [];
      AppTypography.useGoogleFonts = false;
      RidenSnackbar.debugSink = (k, t, m) {
        toasts.add(m);
        throw _Toast(m); // no Get overlay in the test app
      };
    });
    tearDown(() {
      AppTypography.useGoogleFonts = true;
      RidenSnackbar.debugSink = null;
    });

    Future<List<DocumentPagesSubmission>> pump(
      WidgetTester tester, {
      required DocumentPageRules rules,
      required List<DocumentPage> picks,
      DocumentCheckController? controller,
      List<DocumentPageInfo> onFile = const [],
      double textScale = 1,
    }) async {
      final sent = <DocumentPagesSubmission>[];
      final queue = [...picks];
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (context, child) => MaterialApp(
            theme: ThemeData.dark(),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(textScale),
                ),
                child: Scaffold(
                  body: DocumentPagesSheet(
                    title: "Upload Driver's licence",
                    documentType: 'mb_licence',
                    rules: rules,
                    onFile: onFile,
                    loadThumbnails: false,
                    controller: controller,
                    picker: (_) async =>
                        queue.isEmpty ? null : queue.removeAt(0),
                    onSubmit: sent.add,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return sent;
    }

    testWidgets(
      'Front + Back + an extra page, one Submit with page 1\'s token',
      (tester) async {
        final service = DocumentCheckService(
          send: (_, _) async => http.Response(
            jsonEncode({
              'checked': true,
              'passed': true,
              'qc_token': 'tok.front',
            }),
            200,
          ),
        );
        final check = DocumentCheckController(
          documentType: 'mb_licence',
          service: service,
        );
        addTearDown(check.dispose);
        final sent = await pump(
          tester,
          rules: const DocumentPageRules(sides: ['Front', 'Back']),
          picks: [_page(_jpeg), _page(_jpeg2), _page(_pdf, 'extra.pdf')],
          controller: check,
          onFile: const [DocumentPageInfo(url: '/u/old.jpg')],
        );
        expect(find.text('On file now: 1 page'), findsOneWidget);
        await tester.tap(find.byKey(const Key('doc-page-side-0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('doc-page-side-1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('doc-page-add')));
        await tester.pumpAndSettle();
        expect(find.text('extra.pdf'), findsOneWidget);
        expect(find.text('3 of 10 pages'), findsOneWidget);

        await tester.tap(find.byKey(const Key('doc-pages-submit')));
        await tester.pump();
        final s = sent.single;
        expect(s.pages, [_jpeg, _jpeg2, _pdf]);
        expect(s.labels, ['Front', 'Back', '']);
        expect(s.qcToken, 'tok.front');
      },
    );

    testWidgets('short screens keep Submit visible and the handle dismisses',
        (tester) async {
      tester.view.physicalSize = const Size(390, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (context, child) => MaterialApp(
            theme: ThemeData.dark(),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  key: const Key('open-doc-pages'),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    enableDrag: false,
                    builder: (_) => DocumentPagesSheet(
                      title: 'Upload Insurance',
                      documentType: 'insurance',
                      rules: const DocumentPageRules(),
                      asksExpiry: true,
                      picker: (_) async => null,
                      onSubmit: (_) {},
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open-doc-pages')));
      await tester.pumpAndSettle();

      final submit = find.byKey(const Key('doc-pages-submit'));
      expect(submit, findsOneWidget);
      expect(tester.getRect(submit).bottom, lessThanOrEqualTo(568));
      expect(
        tester.getRect(find.byKey(const Key('doc-pages-sheet-surface'))).height,
        lessThan(568 * 0.9),
      );
      expect(tester.takeException(), isNull);

      await tester.drag(
        find.byKey(const Key('doc-pages-drag-handle')),
        const Offset(0, 100),
      );
      await tester.pumpAndSettle();
      expect(submit, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('page tiles do not overflow with enlarged text', (tester) async {
      tester.view.physicalSize = const Size(390, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await pump(
        tester,
        rules: const DocumentPageRules(),
        picks: const [],
        textScale: 1.3,
      );
      expect(find.byKey(const Key('doc-page-add')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('guideline sheet keeps Continue visible on a short screen',
        (tester) async {
      tester.view.physicalSize = const Size(390, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (context, child) => MaterialApp(
            theme: ThemeData.dark(),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  key: const Key('open-guideline'),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    enableDrag: false,
                    builder: (_) => DocumentGuidelineSheet(
                      title: 'Insurance',
                      description: 'Upload a clear copy of your document.',
                      onContinue: Navigator.of(context).pop,
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open-guideline')));
      await tester.pumpAndSettle();

      final continueLabel = find.text('Continue');
      expect(continueLabel, findsOneWidget);
      expect(
        tester.getRect(continueLabel).bottom,
        lessThanOrEqualTo(568),
      );
      expect(
        tester
            .getRect(find.byKey(const Key('doc-guideline-sheet-surface')))
            .height,
        lessThan(568 * 0.9),
      );
      expect(tester.takeException(), isNull);

      await tester.drag(
        find.byKey(const Key('doc-guideline-drag-handle')),
        const Offset(0, 100),
      );
      await tester.pumpAndSettle();
      expect(continueLabel, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Submit is held until the Back is there', (tester) async {
      final sent = await pump(
        tester,
        rules: const DocumentPageRules(sides: ['Front', 'Back']),
        picks: [_page(_pdf, 'front.pdf')],
      );
      await tester.tap(find.byKey(const Key('doc-page-side-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('doc-pages-submit')));
      await tester.pump();
      expect(tester.takeException(), isA<_Toast>());
      expect(toasts, ['Add the Back too.']);
      expect(sent, isEmpty);
    });

    testWidgets('a removed page 1 drops its token; a PDF page 1 has none', (
      tester,
    ) async {
      final service = DocumentCheckService(
        send: (_, _) async => http.Response(
          jsonEncode({'checked': true, 'passed': true, 'qc_token': 'tok.old'}),
          200,
        ),
      );
      final check = DocumentCheckController(
        documentType: 'insurance',
        service: service,
      );
      addTearDown(check.dispose);
      final sent = await pump(
        tester,
        rules: const DocumentPageRules(),
        picks: [_page(_jpeg), _page(_pdf, 'policy.pdf')],
        controller: check,
      );
      await tester.tap(find.byKey(const Key('doc-page-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('doc-page-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('doc-page-extra-0-remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('doc-pages-submit')));
      await tester.pump();
      expect(sent.single.pages, [_pdf]);
      expect(sent.single.labels, isNull);
      expect(sent.single.qcToken, isNull);
    });
  });

  // ── profile photo later + licence number ──────────────────────────
  group('profile photo answer', () {
    test('a first photo is applied at once', () {
      final r = ProfilePhotoUpdate.parse({
        'applied_fields': ['profile_picture'],
        'pending_fields': [],
        'profile': {'profile_picture': '/uploads/profile/a.jpg'},
      }, uploadedUrl: '/uploads/quarantine/a.jpg');
      expect(r.applied, isTrue);
      expect(r.url, '/uploads/profile/a.jpg');
    });

    test('a change (or an older server) goes to review', () {
      expect(
        ProfilePhotoUpdate.parse({
          'requires_approval': true,
          'pending_fields': ['profile_picture'],
        }).applied,
        isFalse,
      );
      expect(ProfilePhotoUpdate.parse({'message': 'ok'}).applied, isFalse);
      expect(ProfilePhotoUpdate.parse('nope').applied, isFalse);
    });

    test('licence number: top level or profile; none until approved', () {
      expect(licenceNumberOf({'license_number': 'D123-456'}), 'D123-456');
      expect(
        licenceNumberOf({
          'profile': {'license_number': ' X9 '},
        }),
        'X9',
      );
      expect(licenceNumberOf({'license_number': null}), isNull);
      expect(licenceNumberOf({'license_number': ''}), isNull);
      expect(licenceNumberOf(null), isNull);
    });
  });
}
