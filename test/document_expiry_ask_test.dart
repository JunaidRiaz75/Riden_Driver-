// Owner request (2026-11-29): "ask the driver to add the expiry date of
// licence, registration, inspection, abstract and criminal check when he
// uploads the document" — and never for the profile photo or car photos.
// - the rule: the server's `asks_expiry`, else key + label on the phone;
// - pre-fill from `submitted_expiry_date`, a past date never pre-filled;
// - the past-date guard;
// - `expiry_date` on both upload requests (whole document, once);
// - the pages sheet: Submit held until the date is set, then sent;
// - the card: "Expires … (you entered)" while in review.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Menu/Document/document_checklist.dart';
import 'package:riden_driver_app/Menu/Document/onboarding_document_card.dart';
import 'package:riden_driver_app/Registration/document_pages_sheet.dart';
import 'package:riden_driver_app/models/document_expiry_ask.dart';
import 'package:riden_driver_app/models/document_pages.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/document_upload.dart';

final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
final _now = DateTime(2026, 11, 29, 15);

Map<String, dynamic> _row(String key, String label, {Object? asks}) => {
  'key': key,
  'label': label,
  'asks_expiry': ?asks,
};

void main() {
  group('which uploads ask for an expiry', () {
    test('the server decides when it says so', () {
      expect(
        DocumentExpiryAsk.asks(_row('insurance', 'Insurance', asks: true)),
        isTrue,
      );
      expect(
        DocumentExpiryAsk.asks(
          _row('mb_licence', "Driver's licence", asks: false),
        ),
        isFalse,
      );
    });

    test('an older server: the same rule on the phone', () {
      for (final r in [
        _row('mb_licence', "Driver's licence"),
        _row('az_drivers_license', 'Driver License'),
        _row('vehicle_registration', 'Registration'),
        _row('safety_inspection', 'Safety inspection'),
        _row('driver_abstract', 'Driver abstract'),
        _row('mvr', 'Motor vehicle record'),
        _row('criminal_record_check', 'Criminal record check'),
        _row('police_check', 'Police information check'),
        _row('vulnerable_sector', 'Vulnerable sector check'),
      ]) {
        expect(DocumentExpiryAsk.asks(r), isTrue, reason: r['label'] as String);
      }
      for (final r in [
        _row('profile_photo', 'Profile photo'),
        _row('vehicle_photo_front', 'Vehicle photo (front)'),
        _row('licence_photo', 'Selfie with licence picture'),
        _row('business_licence', 'Business licence'),
        _row('insurance', 'Insurance'),
        _row('bank', 'Void cheque'),
      ]) {
        expect(
          DocumentExpiryAsk.asks(r),
          isFalse,
          reason: r['label'] as String,
        );
      }
      expect(DocumentExpiryAsk.asks(null), isFalse);
    });

    test('record checks and abstracts get the valid-until hint', () {
      expect(
        DocumentExpiryAsk.isRecordCheck(_row('driver_abstract', 'Abstract')),
        isTrue,
      );
      expect(
        DocumentExpiryAsk.isRecordCheck(_row('mb_licence', 'Licence')),
        isFalse,
      );
    });

    test('the checklist parser keeps the new fields', () {
      final rows = DriverDocumentChecklist.parse({
        'documents': [
          {
            'key': 'mb_licence',
            'label': 'Licence',
            'asks_expiry': true,
            'submitted_expiry_date': '2029-04-30',
          },
        ],
      })!.documents;
      expect(rows.single['asks_expiry'], isTrue);
      expect(
        OnboardingItem.fromRow(rows.single).submittedExpiry,
        DateTime(2029, 4, 30),
      );
    });
  });

  group('pre-fill and the past-date guard', () {
    test('a re-upload starts from the date entered last time', () {
      expect(
        DocumentExpiryAsk.prefill({
          'submitted_expiry_date': '2030-01-15',
        }, _now),
        DateTime(2030, 1, 15),
      );
      expect(
        DocumentExpiryAsk.prefill({'submitted_expiry_date': null}, _now),
        isNull,
      );
      expect(
        DocumentExpiryAsk.prefill({'submitted_expiry_date': 'garbage'}, _now),
        isNull,
      );
    });

    test('a date that has passed is never pre-filled or sent', () {
      expect(
        DocumentExpiryAsk.prefill({
          'submitted_expiry_date': '2026-11-28',
        }, _now),
        isNull,
      );
      expect(
        DocumentExpiryAsk.problem(DateTime(2026, 11, 28), _now),
        contains('expired'),
      );
      expect(
        DocumentExpiryAsk.problem(DateTime(2026, 11, 29), _now),
        isNull,
        reason: 'today is fine',
      );
      expect(DocumentExpiryAsk.problem(null, _now), isNotNull);
      expect(
        DocumentExpiryAsk.problem(DateTime(2047, 1, 1), _now),
        isNotNull,
        reason: 'past +20 years',
      );
      expect(DocumentExpiryAsk.format(DateTime(2027, 3, 5)), '2027-03-05');
    });
  });

  group('upload requests', () {
    test('driver document: expiry_date once, for the whole document', () {
      final req = driverDocumentUploadRequest(
        url: Uri.parse('https://api.test/drivers/documents'),
        accessToken: 'a',
        driverId: 'd1',
        documentType: 'mb_licence',
        bytes: _jpeg,
        extraPages: [_jpeg],
        pageLabels: ['Front', 'Back'],
        expiryDate: '2030-01-15',
      );
      expect(req.fields['expiry_date'], '2030-01-15');
      expect(req.files.where((f) => f.field == 'expiry_date'), isEmpty);
    });

    test('vehicle document: expiry_date; none when not asked', () {
      Uri url() => Uri.parse(
        'https://api.test/driver/vehicle/v1/documents/registration',
      );
      final req = vehicleDocumentUploadRequest(
        url: url(),
        accessToken: 'a',
        documentType: 'registration',
        bytes: _jpeg,
        expiryDate: '2027-06-30',
      );
      expect(req.fields, {'expiry_date': '2027-06-30'});
      final none = vehicleDocumentUploadRequest(
        url: url(),
        accessToken: 'a',
        documentType: 'vehicle_photo',
        bytes: _jpeg,
      );
      expect(none.fields, isEmpty);
    });
  });

  group('screens', () {
    setUp(() => AppTypography.useGoogleFonts = false);
    tearDown(() => AppTypography.useGoogleFonts = true);

    Future<void> pump(WidgetTester tester, Widget child) async {
      // A phone-sized window, tall enough for the whole sheet.
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (context, _) => MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      );
    }

    Widget sheet(
      List<DocumentPagesSubmission> sent, {
      bool asks = true,
      DateTime? initial,
    }) => SizedBox(
      height: 840,
      child: DocumentPagesSheet(
        title: 'Upload Registration',
        documentType: 'registration',
        rules: const DocumentPageRules(),
        runCheck: false,
        loadThumbnails: false,
        asksExpiry: asks,
        initialExpiry: initial,
        now: _now,
        picker: (_) async => DocumentPage(bytes: _jpeg, name: 'p.jpg'),
        onSubmit: sent.add,
      ),
    );

    testWidgets('Submit waits for the date, then sends it', (tester) async {
      final sent = <DocumentPagesSubmission>[];
      await pump(tester, sheet(sent));
      expect(
        find.text('Expiry date (printed on the document)'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('doc-page-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('doc-pages-submit')));
      await tester.pump();
      expect(sent, isEmpty, reason: 'disabled without a date');

      await tester.tap(find.byKey(const Key('doc-expiry-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('30 Nov 2026'), findsOneWidget);
      await tester.tap(find.byKey(const Key('doc-pages-submit')));
      await tester.pump();
      expect(sent.single.expiryDate, '2026-11-30');
    });

    testWidgets('a re-upload is pre-filled; no field when not asked', (
      tester,
    ) async {
      final sent = <DocumentPagesSubmission>[];
      await pump(tester, sheet(sent, initial: DateTime(2030, 1, 15)));
      expect(find.text('15 Jan 2030'), findsOneWidget);
      await tester.tap(find.byKey(const Key('doc-page-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('doc-pages-submit')));
      await tester.pump();
      expect(sent.single.expiryDate, '2030-01-15');

      sent.clear();
      await pump(tester, sheet(sent, asks: false));
      expect(find.byKey(const Key('doc-expiry-field')), findsNothing);
      await tester.tap(find.byKey(const Key('doc-page-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('doc-pages-submit')));
      await tester.pump();
      expect(sent.single.expiryDate, isNull);
    });

    testWidgets('the card: "you entered" while in review, not once approved', (
      tester,
    ) async {
      Map<String, dynamic> row(String status) => {
        'key': 'registration',
        'label': 'Registration',
        'uploaded': true,
        'status': status,
        'submitted_expiry_date': '2027-06-30',
      };
      final reviewing = OnboardingChecklist.cards([row('pending')]).single;
      await pump(
        tester,
        OnboardingDocumentCard(
          card: reviewing,
          now: _now,
          loadThumbnails: false,
          onSlotAction: (_) {},
        ),
      );
      expect(find.text('Expires 30 Jun 2027 (you entered)'), findsOneWidget);

      final approved = OnboardingChecklist.cards([row('approved')]).single;
      await pump(
        tester,
        OnboardingDocumentCard(
          card: approved,
          now: _now,
          loadThumbnails: false,
          onSlotAction: (_) {},
        ),
      );
      expect(find.textContaining('(you entered)'), findsNothing);
    });
  });
}
