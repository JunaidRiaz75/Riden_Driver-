// Per-driver document exemptions and "No expiry" (2026-12-10, contract in
// design-previews/staff-messages-contract.md §2–3):
// - exempt rows (driver and vehicle) never count as missing: not the next
//   step, not holding the documents step, not counted on the Menu line,
//   never named by the blocking banner; shown faded, "Not needed for you",
//   no button; the staff reason is never shown;
// - no_expiry rows say "No expiry" and never ask for or warn about a date;
// - older servers (no fields) behave as before.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Menu/Document/document_checklist.dart';
import 'package:riden_driver_app/Menu/Document/onboarding_document_card.dart';
import 'package:riden_driver_app/Registration/registration_sheet.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_sequence.dart';
import 'package:riden_driver_app/features/onboarding/registration_steps.dart';
import 'package:riden_driver_app/models/document_expiry_ask.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/services/missing_document_finder.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

final _now = DateTime(2026, 12, 10, 12);

Map<String, dynamic> _row(
  String key, {
  String? label,
  bool uploaded = false,
  String? status,
  bool? exempt,
  bool? noExpiry,
  String? expiry,
  String? vehicleId,
}) => {
  'key': key,
  'label': label ?? key,
  'uploaded': uploaded,
  'status': status,
  'exempt': ?exempt,
  'exempt_reason': exempt == true ? 'Staff only: has a valid TLC card' : null,
  'no_expiry': ?noExpiry,
  'expiry_date': ?expiry,
  'vehicle_id': ?vehicleId,
};

OnboardingItem _item(Map<String, dynamic> row) =>
    OnboardingItem.fromRow(DriverDocumentChecklist.documentRow(row));

/// Activation status with the documents step needing the driver.
OnboardingProgress _atDocuments() => OnboardingSequence.resolve(
  activation: DriverActivationStatus.parse({
    'verification_status': 'under_review',
    'can_go_online': false,
    'steps': [
      for (final k in ['market', 'profile_photo'])
        {'key': k, 'label': k, 'done': true, 'state': 'done'},
      {
        'key': 'documents',
        'label': 'Documents',
        'done': false,
        'state': 'action_needed',
      },
      {
        'key': 'vehicle',
        'label': 'Vehicle',
        'done': false,
        'state': 'action_needed',
      },
    ],
    'next_step': 'documents',
  })!,
  termsAccepted: true,
);

void main() {
  group('parsing', () {
    test('new fields pass through the checklist row; the reason does not', () {
      final row = DriverDocumentChecklist.documentRow(
        _row('tlc', exempt: true, noExpiry: true, expiry: '2027-01-01'),
      );
      expect(row['exempt'], isTrue);
      expect(row['no_expiry'], isTrue);
      expect(row.containsKey('exempt_reason'), isFalse);
      // No expiry: whatever date the row still carries is not shown.
      expect(row['expires_at'], isNull);
    });

    test('an older server (no fields): not exempt, has its expiry', () {
      final i = _item(
        _row(
          'licence',
          uploaded: true,
          status: 'approved',
          expiry: '2027-05-01',
        ),
      );
      expect(i.exempt, isFalse);
      expect(i.noExpiry, isFalse);
      expect(i.expiresAt, isNotNull);
      // A non-bool value is not true either.
      final odd = OnboardingItem.fromRow({
        'key': 'x',
        'exempt': 'yes',
        'no_expiry': 1,
      });
      expect(odd.exempt, isFalse);
      expect(odd.noExpiry, isFalse);
    });
  });

  group('exempt rows are never missing', () {
    test('not a document to send, the documents step is complete', () {
      final docs = [
        _item(_row('licence', uploaded: true, status: 'pending')),
        _item(_row('tlc', exempt: true)),
        // Uploaded anyway and rejected: still never blocks.
        _item(
          _row('abstract', uploaded: true, status: 'rejected', exempt: true),
        ),
      ];
      expect(RegistrationSteps.documentNeedsUpload(docs[1], _now), isFalse);
      expect(RegistrationSteps.documentNeedsUpload(docs[2], _now), isFalse);
      expect(RegistrationSteps.documentsUploaded(docs, _now), isTrue);
      expect(
        RegistrationSteps.completed(_atDocuments(), docs, _now)['tlc'],
        isTrue,
      );
    });

    test('Continue never resumes at an exempt document', () {
      final p = _atDocuments();
      expect(p.current, OnboardingStep.documents);
      final docs = [_item(_row('tlc', exempt: true)), _item(_row('licence'))];
      expect(RegistrationSteps.resumeKey(p, docs, _now), 'licence');
      // Everything sent but the server still says documents: the first
      // non-exempt one, not the exempt one listed first.
      final sent = [
        _item(_row('tlc', exempt: true)),
        _item(_row('licence', uploaded: true, status: 'pending')),
      ];
      expect(RegistrationSteps.resumeKey(p, sent, _now), 'licence');
    });

    test('no button, no upload, and the card is not unfinished', () {
      final exempt = _item(_row('tlc', exempt: true));
      expect(exempt.actionLabel(_now), isNull);
      expect(exempt.canUpload(_now), isFalse);

      final card = OnboardingChecklist.cards([
        DriverDocumentChecklist.documentRow(
          _row('licence', uploaded: true, status: 'approved'),
        ),
        DriverDocumentChecklist.documentRow({
          ..._row('licence_back', exempt: true),
          'group': 'drivers_licence',
        }),
      ]);
      // The two rows share no group here: one card each.
      expect(card.first.state(_now), DocState.approved);
      final tlcCard = OnboardingChecklist.cards([
        DriverDocumentChecklist.documentRow(_row('tlc', exempt: true)),
      ]).single;
      expect(tlcCard.exempt, isTrue);
      expect(OnboardingDocumentCard.cardChip(tlcCard, _now).$1, 'Not needed');
      expect(OnboardingDocumentCard.statusLine(exempt, _now), isNull);
    });

    test('a licence card with an exempt back slot shows the front state', () {
      final card = OnboardingChecklist.cards([
        DriverDocumentChecklist.documentRow({
          ..._row('licence', uploaded: true, status: 'approved'),
          'group': 'drivers_licence',
          'slot': 'front',
        }),
        DriverDocumentChecklist.documentRow({
          ..._row('licence_back', exempt: true),
          'group': 'drivers_licence',
          'slot': 'back',
        }),
      ]).single;
      expect(card.exempt, isFalse);
      expect(card.state(_now), DocState.approved);
    });

    test('never named by the blocking banner', () {
      expect(
        MissingDocumentFinder.needsAction(
          _row('tlc', status: 'rejected', exempt: true),
        ),
        isFalse,
      );
      expect(
        MissingDocumentFinder.needsAction(_row('tlc', status: 'rejected')),
        isTrue,
      );
    });

    test('never an expiry banner', () {
      final r = _row(
        'tlc',
        uploaded: true,
        status: 'approved',
        exempt: true,
        expiry: '2026-12-12',
      );
      expect(DriverDocumentStatus.tryParse(r, now: _now), isNull);
      final normal = _row(
        'ins',
        uploaded: true,
        status: 'approved',
        expiry: '2026-12-12',
        vehicleId: 'v1',
      );
      expect(DriverDocumentStatus.tryParse(normal, now: _now), isNotNull);
    });
  });

  test('only successfully submitted documents are upload-locked', () {
    final icbcRecord = _item(
      _row(
        'driver_abstract',
        uploaded: true,
        status: 'approved',
        expiry: '2026-12-12',
      ),
    );
    expect(icbcRecord.canUpload(_now), isTrue);
    final requestedIcbcRecord = _item(
      _row('driver_abstract', uploaded: true, status: 'requested'),
    );
    expect(
      RegistrationSteps.uploadLockedKeys([requestedIcbcRecord], _now),
      isEmpty,
    );

    final documents = [
      _item(_row('in_review', uploaded: true, status: 'pending')),
      _item(_row('approved', uploaded: true, status: 'approved')),
      icbcRecord,
      _item(_row('rejected', uploaded: true, status: 'rejected')),
      _item(
        _row(
          'expired',
          uploaded: true,
          status: 'approved',
          expiry: '2026-01-01',
        ),
      ),
      _item(_row('requested', uploaded: true, status: 'requested')),
      _item(_row('missing')),
      _item(_row('exempt', uploaded: true, status: 'pending', exempt: true)),
    ];

    expect(RegistrationSteps.uploadLockedKeys(documents, _now), {
      'in_review',
      'approved',
      'driver_abstract',
    });
  });

  group('no expiry', () {
    test('"No expiry", never a chip, never asks for a date', () {
      final row = _row(
        'licence',
        uploaded: true,
        status: 'approved',
        noExpiry: true,
        expiry: '2026-12-12',
      );
      final i = _item(row);
      expect(i.noExpiry, isTrue);
      expect(i.expiresAt, isNull);
      expect(i.expiryChip(_now), isNull);
      expect(i.expiringSoon(_now), isFalse);
      expect(
        OnboardingDocumentCard.statusLine(i, _now)!.$1,
        OnboardingItem.noExpiryText,
      );
      expect(OnboardingItem.noExpiryText, 'No expiry');

      // The upload never asks for an expiry date (even a licence).
      expect(
        DocumentExpiryAsk.asks({'key': 'licence', 'label': "Driver's licence"}),
        isTrue,
      );
      expect(
        DocumentExpiryAsk.asks({
          'key': 'licence',
          'label': "Driver's licence",
          'no_expiry': true,
        }),
        isFalse,
      );
      expect(
        DocumentExpiryAsk.asks({
          'key': 'licence',
          'asks_expiry': true,
          'no_expiry': true,
        }),
        isFalse,
      );

      // Vehicle rows (raw, not through documentRow) too.
      final vehicle = OnboardingItem.fromRow({
        ..._row(
          'registration',
          uploaded: true,
          status: 'approved',
          noExpiry: true,
          expiry: '2026-12-12',
        ),
        '_vehicle_id': 'v1',
      });
      expect(vehicle.expiresAt, isNull);
      expect(vehicle.expiryChip(_now), isNull);
      expect(
        DriverDocumentStatus.tryParse(
          _row('registration', noExpiry: true, expiry: '2026-12-12'),
          now: _now,
        ),
        isNull,
      );
    });

    test('a dated approved document still says Valid until', () {
      final i = _item(
        _row(
          'licence',
          uploaded: true,
          status: 'approved',
          expiry: '2028-01-01',
        ),
      );
      expect(
        OnboardingDocumentCard.statusLine(i, _now)!.$1,
        startsWith('Valid until'),
      );
    });
  });

  group('widgets', () {
    void fonts() {
      AppTypography.useGoogleFonts = false;
      addTearDown(() => AppTypography.useGoogleFonts = true);
    }

    testWidgets(
      'Documents card: faded, "Not needed for you", no button, no reason',
      (tester) async {
        fonts();
        final card = OnboardingChecklist.cards([
          DriverDocumentChecklist.documentRow(_row('tlc', exempt: true)),
        ]).single;
        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (context, child) => MaterialApp(
              theme: ThemeData.dark(),
              home: Scaffold(
                body: OnboardingDocumentCard(
                  card: card,
                  now: _now,
                  loadThumbnails: false,
                  onSlotAction: (_) {},
                ),
              ),
            ),
          ),
        );
        expect(find.text('Not needed for you'), findsOneWidget);
        expect(find.textContaining('TLC'), findsNothing);
        expect(
          find.byKey(const Key('onboarding-slot-action-tlc')),
          findsNothing,
        );
        final opacity = tester.widget<Opacity>(
          find.byKey(const Key('onboarding-slot-tlc')),
        );
        expect(opacity.opacity, closeTo(0.45, 0.001));
      },
    );

    testWidgets('Documents card: "No expiry" on an approved document', (
      tester,
    ) async {
      fonts();
      final card = OnboardingChecklist.cards([
        DriverDocumentChecklist.documentRow(
          _row('licence', uploaded: true, status: 'approved', noExpiry: true),
        ),
      ]).single;
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (context, child) => MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: OnboardingDocumentCard(
                card: card,
                now: _now,
                loadThumbnails: false,
                onSlotAction: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('No expiry'), findsOneWidget);
    });

    testWidgets(
      'Registration list: exempt row faded, no tick, tap does nothing',
      (tester) async {
        fonts();
        tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final rows = [
          DriverDocumentChecklist.documentRow(_row('licence')),
          DriverDocumentChecklist.documentRow(_row('tlc', exempt: true)),
        ];
        final docs = OnboardingChecklist.items(rows);
        final p = _atDocuments();
        final taps = <String>[];
        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (context, child) => GetMaterialApp(
              theme: ThemeData.dark(),
              home: Scaffold(
                body: RegistrationSheet(
                  documents: rows,
                  completedItems: RegistrationSteps.completed(p, docs, _now),
                  lockedKeys: RegistrationSteps.lockedKeys(p, docs),
                  progressLabel: RegistrationSteps.progressLabel(p),
                  isContinueEnabled: true,
                  onContinue: () {},
                  onItemTap: taps.add,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('registration-exempt-tlc')),
          findsOneWidget,
        );
        // Legal Agreements is ticked; the exempt row is not.
        expect(
          find.descendant(
            of: find.byKey(const Key('registration-item-tlc')),
            matching: find.text('Submitted'),
          ),
          findsNothing,
        );
        await tester.tap(find.byKey(const Key('registration-item-tlc')));
        await tester.tap(find.byKey(const Key('registration-item-licence')));
        expect(taps, ['licence']);
      },
    );

    testWidgets(
      'Registration list: uploaded documents are locked and disabled',
      (tester) async {
        fonts();
        tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final rows = [
          DriverDocumentChecklist.documentRow(
            _row(
              'driver_abstract',
              label: 'ICBC Record',
              uploaded: true,
              status: 'approved',
              expiry: '2026-12-12',
            ),
          ),
        ];
        final taps = <String>[];
        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (context, child) => GetMaterialApp(
              theme: ThemeData.dark(),
              home: Scaffold(
                body: RegistrationSheet(
                  documents: rows,
                  completedItems: const {'driver_abstract': true},
                  readOnlyKeys: RegistrationSteps.uploadLockedKeys([
                    _item(rows.first),
                  ], _now),
                  isContinueEnabled: true,
                  onContinue: () {},
                  onItemTap: taps.add,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('ICBC Record'), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('registration-item-driver_abstract')),
        );
        expect(taps, isEmpty);
      },
    );
  });
}
