// Owner request: "driver onboarding process should be in sequence from
// beginning to the end." One ordered step list (city → legal agreements →
// profile photo → documents → vehicle → review), driven by
// GET /drivers/me/activation-status + /users/me/terms-status:
// - the resolver: resumes at the first unfinished step, "Step N of M", no
//   jumping forward past an unfinished step, finished steps stay openable;
// - the Registration rows mapped onto it (locks, ✓, what Continue opens);
// - where sign-in / launch / Home's banner land;
// - the Approval status screen resuming the sequence for the terms.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Registration/compliance_screen.dart';
import 'package:riden_driver_app/Registration/activation_status_screen.dart';
import 'package:riden_driver_app/Registration/registration_sheet.dart';
import 'package:riden_driver_app/auth/post_sign_in.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_sequence.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/features/onboarding/registration_steps.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

import 'support/device_harness.dart';

Map<String, dynamic> _step(String key, String state, {String? reason}) => {
  'key': key,
  'label': key,
  'done': state == 'done',
  'state': state,
  'reason': ?reason,
};

/// An activation-status body: [states] overrides the default per step.
Map<String, dynamic> _status({
  Map<String, String> states = const {},
  String verification = 'under_review',
  bool canGoOnline = false,
  String? vehicleReason,
}) {
  final s = {
    'market': 'done',
    'profile_photo': 'done',
    'license': 'pending',
    'documents': 'action_needed',
    'vehicle': 'action_needed',
    'record_check_certificate': 'pending',
    ...states,
  };
  final steps = [
    for (final e in s.entries)
      _step(
        e.key,
        e.value,
        reason: e.key == 'vehicle' && e.value != 'done' ? vehicleReason : null,
      ),
    {
      'key': 'bank_details',
      'label': 'Bank details',
      'done': false,
      'state': 'action_needed',
      'blocking': false,
    },
  ];
  final next = s.entries
      .where((e) => e.value == 'action_needed')
      .map((e) => e.key)
      .firstOrNull;
  return {
    'verification_status': verification,
    'can_go_online': canGoOnline,
    'steps': steps,
    'next_step': next,
    'message': 'm',
  };
}

DriverActivationStatus _parse(Map<String, dynamic> body) =>
    DriverActivationStatus.parse(body)!;

OnboardingProgress _resolve(
  Map<String, dynamic> body, {
  bool? terms = true,
  bool needsDriverOnboarding = false,
  bool documentResubmissionNeeded = false,
}) => OnboardingSequence.resolve(
  activation: _parse(body),
  termsAccepted: terms,
  needsDriverOnboarding: needsDriverOnboarding,
  documentResubmissionNeeded: documentResubmissionNeeded,
);

OnboardingItem _doc(String key, {bool uploaded = false, String? status}) =>
    OnboardingItem.fromRow({
      'key': key,
      'label': key,
      'uploaded': uploaded,
      'status': ?status,
    });

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  group('the resolver', () {
    test(
      'a new driver resumes at the terms: Step 2 of 6, later steps locked',
      () {
        final p = _resolve(
          _status(states: {'profile_photo': 'action_needed'}),
          terms: false,
        );
        expect(p.current, OnboardingStep.terms);
        expect(p.progressLabel, 'Step 2 of 6');
        expect(p.total, 6);
        expect(p.driverStepsLeft, isTrue);
        expect(p.gates, isTrue);
        // Back is allowed…
        expect(p.canOpen(OnboardingStep.city), isTrue);
        expect(p.canOpen(OnboardingStep.profilePhoto), isFalse);
        expect(p.canOpen(OnboardingStep.terms), isTrue);
        // …forward past the unfinished step is not.
        expect(p.canOpen(OnboardingStep.documents), isFalse);
        expect(p.canOpen(OnboardingStep.vehicle), isFalse);
        expect(p.canOpen(OnboardingStep.review), isFalse);
        expect(
          p.view(OnboardingStep.vehicle).status,
          OnboardingStepStatus.locked,
        );
      },
    );

    test('terms accepted: documents next, the vehicle stays locked', () {
      final p = _resolve(_status());
      expect(p.current, OnboardingStep.documents);
      expect(p.stepNumber, 4);
      expect(p.canOpen(OnboardingStep.documents), isTrue);
      expect(p.canOpen(OnboardingStep.vehicle), isFalse);
    });

    test(
      'documents in review count as the driver\'s part done: vehicle next',
      () {
        final p = _resolve(
          _status(states: {'documents': 'pending'}, vehicleReason: 'none'),
        );
        expect(
          p.view(OnboardingStep.documents).status,
          OnboardingStepStatus.inReview,
        );
        expect(p.current, OnboardingStep.vehicle);
        expect(p.progressLabel, 'Step 5 of 6');
      },
    );

    test('everything in: Review, no driver steps left, nothing locked', () {
      final p = _resolve(
        _status(
          states: {'documents': 'pending', 'vehicle': 'pending'},
          vehicleReason: 'review',
        ),
      );
      expect(p.current, OnboardingStep.review);
      expect(p.driverStepsLeft, isFalse);
      expect(p.progressLabel, 'Step 6 of 6');
      for (final s in OnboardingStep.values) {
        expect(p.canOpen(s), isTrue, reason: s.name);
      }
    });

    test('a document rejected after the car went in: back to documents, the '
        'car (done earlier) is not opened ahead of it', () {
      final p = _resolve(_status(states: {'vehicle': 'done'}));
      expect(p.current, OnboardingStep.documents);
      expect(p.view(OnboardingStep.vehicle).isFinished, isTrue);
      expect(p.canOpen(OnboardingStep.vehicle), isFalse);
    });

    test('the backend order wins: a missing city comes first', () {
      final p = _resolve(
        _status(states: {'market': 'action_needed'}),
        terms: false,
      );
      expect(p.current, OnboardingStep.city);
      expect(p.stepNumber, 1);
      expect(p.canOpen(OnboardingStep.terms), isFalse);
    });

    test('an auto-enrolled account starts at the city', () {
      final p = _resolve(_status(), needsDriverOnboarding: true);
      expect(p.current, OnboardingStep.city);
    });

    test('unknown terms status leaves legal agreements unfinished', () {
      final p = _resolve(_status(), terms: null);
      expect(p.current, OnboardingStep.terms);
      expect(p.view(OnboardingStep.terms).isFinished, isFalse);
    });

    test(
      'an activated driver is never gated, even with an expired document',
      () {
        final p = _resolve(
          _status(
            states: {'documents': 'action_needed'},
            verification: 'verified',
            canGoOnline: true,
          ),
          terms: false,
        );
        expect(p.activated, isTrue);
        expect(p.gates, isFalse);
        expect(p.driverStepsLeft, isFalse);
        for (final s in OnboardingStep.values) {
          expect(p.canOpen(s), isTrue, reason: s.name);
        }
      },
    );

    test('verified but held by the photo check is still activated', () {
      final p = _resolve(_status(verification: 'verified'));
      expect(p.activated, isTrue);
      expect(p.gates, isFalse);
    });

    test('a rejected application is not resumed or gated', () {
      final p = _resolve({..._status(), 'verification_status': 'rejected'});
      expect(p.rejected, isTrue);
      expect(p.gates, isFalse);
      expect(p.current, OnboardingStep.review);
    });

    test('an older server (no endpoint) never gates', () {
      final p = OnboardingSequence.resolve(
        activation: DriverActivationStatus.legacyServer,
        termsAccepted: false,
        documentsUploaded: false,
      );
      expect(p.gates, isFalse);
      expect(p.current, OnboardingStep.terms);
      expect(p.canOpen(OnboardingStep.vehicle), isTrue);
    });

    test('no answer at all never gates', () {
      final p = OnboardingSequence.resolve(termsAccepted: false);
      expect(p.gates, isFalse);
    });

    test('bank details (non-blocking) are not a step', () {
      final p = _resolve(
        _status(
          states: {'documents': 'pending', 'vehicle': 'pending'},
          vehicleReason: 'review',
        ),
      );
      expect(p.steps.map((s) => s.step), OnboardingStep.values);
      expect(p.driverStepsLeft, isFalse);
    });
  });

  group('Registration rows on the sequence', () {
    final now = DateTime(2026, 10, 12);
    final docs = [
      _doc('driving_license', uploaded: true, status: 'pending'),
      _doc('insurance', uploaded: true, status: 'rejected'),
      _doc('record_check'),
    ];

    test('rows are in onboarding order', () {
      expect(RegistrationSteps.orderedKeys(docs), [
        'city',
        'legal_agreements',
        'profile_photo',
        'driving_license',
        'insurance',
        'record_check',
        'add_car',
      ]);
    });

    test('a missing profile photo is not marked submitted by default', () {
      final status = _status();
      status['steps'] = (status['steps'] as List)
          .where((step) => step['key'] != 'profile_photo')
          .toList();
      final progress = OnboardingSequence.resolve(
        activation: _parse(status),
        termsAccepted: false,
      );
      final completed = RegistrationSteps.completed(progress, const [], now);

      expect(completed[RegistrationSteps.profilePhotoKey], isFalse);
    });

    test('at the terms: photo, documents and the car are locked', () {
      final p = _resolve(_status(), terms: false);
      expect(RegistrationSteps.lockedKeys(p, docs), {
        'profile_photo',
        'driving_license',
        'insurance',
        'record_check',
        'add_car',
      });
      expect(RegistrationSteps.resumeKey(p, docs, now), 'legal_agreements');
      expect(
        RegistrationSteps.progressLabel(p),
        'Step 2 of 6 · Legal Agreements',
      );
    });

    test('at the documents: Continue opens the first one still to send', () {
      final p = _resolve(_status());
      expect(RegistrationSteps.lockedKeys(p, docs), {'add_car'});
      // The rejected insurance comes before the missing record check.
      expect(RegistrationSteps.resumeKey(p, docs, now), 'insurance');
      final done = RegistrationSteps.completed(p, docs, now);
      expect(done['legal_agreements'], isTrue);
      expect(done['driving_license'], isTrue); // in review: sent
      expect(done['insurance'], isFalse);
      expect(done['record_check'], isFalse);
      expect(done['add_car'], isFalse);
    });

    test('all in: nothing locked, Continue opens the approval status', () {
      final p = _resolve(
        _status(
          states: {'documents': 'pending', 'vehicle': 'pending'},
          vehicleReason: 'review',
        ),
      );
      expect(RegistrationSteps.lockedKeys(p, docs), isEmpty);
      expect(RegistrationSteps.resumeKey(p, docs, now), isNull);
    });

    test(
      'documents uploaded drives an older server without a documents step',
      () {
        expect(RegistrationSteps.documentsUploaded(null, now), isNull);
        expect(RegistrationSteps.documentsUploaded(docs, now), isFalse);
        expect(
          RegistrationSteps.documentsUploaded([
            _doc('a', uploaded: true, status: 'approved'),
          ], now),
          isTrue,
        );
      },
    );
  });

  group('where entry points land', () {
    test('sign-in / launch: enrollment, sequence, approval or Home', () {
      expect(
        OnboardingService.landing(needsDriverOnboarding: true, progress: null),
        OnboardingLanding.enrollment,
      );
      expect(
        OnboardingService.landing(
          needsDriverOnboarding: false,
          progress: _resolve(_status()),
        ),
        OnboardingLanding.sequence,
      );
      // Everything is submitted, but activation is still pending.
      expect(
        OnboardingService.landing(
          needsDriverOnboarding: false,
          progress: _resolve(
            _status(
              states: {'documents': 'pending', 'vehicle': 'pending'},
              vehicleReason: 'review',
            ),
          ),
        ),
        OnboardingLanding.approvalStatus,
      );
      expect(
        OnboardingService.landing(
          needsDriverOnboarding: false,
          progress: _resolve(_status(verification: 'rejected')),
        ),
        OnboardingLanding.approvalStatus,
      );
      // No answer cannot be treated as approval.
      expect(
        OnboardingService.landing(needsDriverOnboarding: false, progress: null),
        OnboardingLanding.approvalStatus,
      );
      // Activated: Home.
      expect(
        OnboardingService.landing(
          needsDriverOnboarding: false,
          progress: _resolve(
            _status(verification: 'verified', canGoOnline: true),
          ),
        ),
        OnboardingLanding.home,
      );
    });

    test('a rejected document after submission resumes Approval Status', () {
      final progress = _resolve(_status(), documentResubmissionNeeded: true);
      expect(
        OnboardingService.landing(
          needsDriverOnboarding: false,
          progress: progress,
        ),
        OnboardingLanding.approvalStatus,
      );
    });

    test(
      "Home's banner opens the sequence only while a driver step is left",
      () {
        expect(OnboardingService.opensSequence(_resolve(_status())), isTrue);
        expect(
          OnboardingService.opensSequence(
            _resolve(
              _status(
                states: {'documents': 'pending', 'vehicle': 'pending'},
                vehicleReason: 'review',
              ),
            ),
          ),
          isFalse,
        );
        expect(
          OnboardingService.opensSequence(
            _resolve({..._status(), 'verification_status': 'rejected'}),
          ),
          isFalse,
        );
      },
    );

    test('terms status: compliant or not required counts as done', () {
      expect(OnboardingService.termsDone(null), isNull);
      expect(OnboardingService.termsDone({}), isNull);
      expect(
        OnboardingService.termsDone({
          'is_compliant': true,
          'requires_terms_acceptance': true,
        }),
        isTrue,
      );
      expect(
        OnboardingService.termsDone({
          'is_compliant': false,
          'requires_terms_acceptance': false,
        }),
        isTrue,
      );
      expect(
        OnboardingService.termsDone({
          'is_compliant': false,
          'requires_terms_acceptance': true,
        }),
        isFalse,
      );
    });
  });

  group('sign-in landing against a scripted server', () {
    late Wire wire;

    setUp(() {
      resetDeviceState();
      Get.reset();
      DriverActivationService.I.reset();
      OnboardingService.I.reset();
      wire = Wire();
    });
    tearDown(() {
      Get.reset();
      DriverActivationService.I.reset();
      OnboardingService.I.reset();
    });

    Future<AuthController> signedIn() async {
      final auth = Get.put(AuthController());
      await auth.ready;
      auth.token.value = 'tok';
      auth.driverMarketId.value = 'm1';
      return auth;
    }

    FutureOr<http.Response> Function(http.Request) server({
      required Object activation,
      int activationCode = 200,
      Map<String, dynamic>? terms,
    }) => (req) {
      if (req.url.path.endsWith('/drivers/me/activation-status')) {
        return json(activation, activationCode);
      }
      if (req.url.path.endsWith('/users/me/terms-status')) {
        return json(
          terms ??
              {
                'is_compliant': true,
                'requires_terms_acceptance': true,
                'market_id': 'm1',
                'role': 'driver',
              },
        );
      }
      return json({'detail': 'not found'}, 404);
    };

    test('documents still to send: the sequence', () async {
      final landing = await withServer(
        wire,
        server(activation: _status()),
        () async {
          final auth = await signedIn();
          return resolveLanding(auth);
        },
      );
      expect(landing, OnboardingLanding.sequence);
      expect(OnboardingService.I.terms.value, isTrue);
    });

    test(
      'terms not accepted yet: the sequence (even with documents in review)',
      () async {
        final landing = await withServer(
          wire,
          server(
            activation: _status(
              states: {'documents': 'pending', 'vehicle': 'pending'},
              vehicleReason: 'review',
            ),
            terms: {
              'is_compliant': false,
              'requires_terms_acceptance': true,
              'market_id': 'm1',
              'role': 'driver',
            },
          ),
          () async => resolveLanding(await signedIn()),
        );
        expect(landing, OnboardingLanding.sequence);
        expect(OnboardingService.I.progress().current, OnboardingStep.terms);
      },
    );

    test('new registration requires explicit legal acceptance', () async {
      await signedIn();
      await OnboardingService.I.requireExplicitTermsAcceptance();

      final done = await withServer(
        wire,
        server(
          activation: _status(),
          terms: {
            'is_compliant': true,
            'requires_terms_acceptance': true,
            'market_id': 'm1',
            'role': 'driver',
          },
        ),
        OnboardingService.I.refreshTerms,
      );

      expect(done, isFalse);
      expect(
        OnboardingService.I.progress(activation: _parse(_status())).current,
        OnboardingStep.terms,
      );

      await OnboardingService.I.recordTermsAccepted();
      expect(OnboardingService.I.terms.value, isTrue);
    });

    test(
      'submitted driver remains on approval status while under review',
      () async {
        final landing = await withServer(
          wire,
          server(
            activation: _status(
              states: {'documents': 'pending', 'vehicle': 'pending'},
              vehicleReason: 'review',
            ),
          ),
          () async => resolveLanding(await signedIn()),
        );
        expect(landing, OnboardingLanding.approvalStatus);
      },
    );

    test(
      'document rejection after submission stays on Approval Status at relaunch',
      () async {
        final landing = await withServer(wire, (request) {
          if (request.url.path.endsWith('/drivers/documents/checklist')) {
            return json({
              'market_assigned': true,
              'documents': [
                {
                  'key': 'driver_license',
                  'label': "Driver's licence",
                  'uploaded': true,
                  'status': 'rejected',
                  'rejection_reason': 'The photo is blurry',
                },
              ],
            });
          }
          return server(activation: _status())(request);
        }, () async => resolveLanding(await signedIn()));

        expect(landing, OnboardingLanding.approvalStatus);
      },
    );

    test('activated: Home', () async {
      final landing = await withServer(
        wire,
        server(
          activation: _status(verification: 'verified', canGoOnline: true),
        ),
        () async => resolveLanding(await signedIn()),
      );
      expect(landing, OnboardingLanding.home);
    });

    test('server down: approval status, never a guess', () async {
      final landing = await withServer(
        wire,
        server(activation: {'detail': 'boom'}, activationCode: 500),
        () async => resolveLanding(await signedIn()),
      );
      expect(landing, OnboardingLanding.approvalStatus);
    });

    test(
      'auto-enrolled account: enrollment, without asking the server',
      () async {
        final landing = await withServer(
          wire,
          server(activation: _status()),
          () async {
            final auth = await signedIn();
            auth.needsDriverOnboarding.value = true;
            return resolveLanding(auth);
          },
        );
        expect(landing, OnboardingLanding.enrollment);
        expect(wire.requests, isEmpty);
      },
    );
  });

  group('screens', () {
    setUp(() {
      AppTypography.useGoogleFonts = false;
      resetDeviceState();
      Get.reset();
      DriverActivationService.I.reset();
      OnboardingService.I.reset();
    });
    tearDown(() {
      AppTypography.useGoogleFonts = true;
      Get.reset();
      DriverActivationService.I.reset();
      OnboardingService.I.reset();
    });

    Widget app(Widget home) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (context, child) =>
          GetMaterialApp(theme: ThemeData.dark(), home: home),
    );

    void bigScreen(WidgetTester tester) {
      tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
    }

    testWidgets('Registration sheet hides profile photo from document rows', (
      tester,
    ) async {
      bigScreen(tester);
      final now = DateTime.now();
      final docs = [_doc('driving_license')];
      final p = _resolve(_status(states: {'profile_photo': 'action_needed'}));
      final taps = <String>[];
      var dismissals = 0;
      await tester.pumpWidget(
        app(
          Scaffold(
            body: RegistrationSheet(
              documents: const [
                {'key': 'driving_license', 'label': "Driver's licence"},
                {'key': 'driver_profile_picture', 'label': 'Profile photo'},
              ],
              completedItems: RegistrationSteps.completed(p, docs, now),
              lockedKeys: RegistrationSteps.lockedKeys(p, docs),
              readOnlyKeys: {
                RegistrationSteps.legalKey,
                ...RegistrationSteps.uploadLockedKeys(docs, now),
              },
              progressLabel: RegistrationSteps.progressLabel(p),
              isContinueEnabled: true,
              onContinue: () => taps.add('continue'),
              onItemTap: taps.add,
              onDismiss: () => dismissals++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Step 3 of 6 · Profile photo'), findsOneWidget);

      // The profile photo remains a required step, but is not a document row.
      double y(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(find.text('City'), findsNothing);
      expect(find.text('Profile photo'), findsNothing);
      expect(find.textContaining('Optional'), findsNothing);
      expect(
        find.byKey(const Key('registration-hint-profile_photo')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('registration-item-profile_photo')),
        findsNothing,
      );
      expect(y('Legal Agreements'), lessThan(y("Driver's licence")));
      expect(y("Driver's licence"), lessThan(y('Add a Car')));

      // The submitted license and later steps are locked until the photo.
      expect(find.text('Submitted'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsNWidgets(3));
      await tester.drag(
        find.byKey(const Key('registration-drag-handle')),
        const Offset(0, 120),
      );
      await tester.pumpAndSettle();
      expect(dismissals, 1);
      await tester.tap(
        find.byKey(const Key('registration-item-legal_agreements')),
      );
      await tester.tap(find.text('Continue'));
      expect(taps, ['continue']);
    });

    testWidgets('submitted legal and document rows are locked', (
      tester,
    ) async {
      bigScreen(tester);
      final now = DateTime.now();
      final documents = [
        _doc('driving_license', uploaded: true, status: 'pending'),
      ];
      final progress = _resolve(_status());
      final taps = <String>[];
      await tester.pumpWidget(
        app(
          Scaffold(
            body: RegistrationSheet(
              documents: const [
                {'key': 'driving_license', 'label': "Driver's licence"},
              ],
              completedItems: RegistrationSteps.completed(
                progress,
                documents,
                now,
              ),
              lockedKeys: RegistrationSteps.lockedKeys(progress, documents),
              readOnlyKeys: {
                RegistrationSteps.legalKey,
                ...RegistrationSteps.uploadLockedKeys(documents, now),
              },
              isContinueEnabled: true,
              onContinue: () {},
              onItemTap: taps.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.lock_outline), findsNWidgets(3));
      expect(
        find.byKey(const Key('registration-item-profile_photo')),
        findsNothing,
      );
      for (final key in [
        RegistrationSteps.legalKey,
        'driving_license',
      ]) {
        await tester.tap(find.byKey(Key('registration-item-$key')));
      }
      expect(taps, isEmpty);
    });

    testWidgets(
      'Compliance Criteria opens legal terms before Registration until accepted',
      (tester) async {
        bigScreen(tester);
        final auth = Get.put(AuthController());
        await auth.ready;
        auth.token.value = 'tok';
        auth.driverMarketId.value = 'm1';
        final wire = Wire();
        var termsAccepted = false;

        await withServer(
          wire,
          (request) {
            if (request.url.path.endsWith('/drivers/me/activation-status')) {
              return json(_status(states: {'profile_photo': 'action_needed'}));
            }
            if (request.url.path.endsWith('/drivers/documents/checklist')) {
              return json({
                'market_assigned': true,
                'documents': [
                  {'key': 'driving_license', 'label': "Driver's licence"},
                ],
              });
            }
            if (request.url.path.endsWith('/users/me/terms-status')) {
              return json({
                'is_compliant': termsAccepted,
                'requires_terms_acceptance': !termsAccepted,
                'terms_body': 'Driver legal agreement',
              });
            }
            if (request.method == 'POST' &&
                request.url.path.endsWith('/users/me/terms/accept')) {
              termsAccepted = true;
              return json({'success': true});
            }
            return json({'detail': 'not found'}, 404);
          },
          () async {
            await tester.pumpWidget(app(const ComplianceScreen()));
            await tester.pumpAndSettle();
            expect(find.text('Compliance Criteria'), findsOneWidget);

            await tester.tap(find.text('Continue'));
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('LegalTermsSheet')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('RegistrationSheet')),
              findsNothing,
            );

            await tester.tap(
              find.text('I have read and agree to the Terms & Conditions'),
            );
            await tester.pump();
            await tester.tap(find.text('Accept & Continue'));
            await tester.pumpAndSettle();
            expect(wire.to('POST /users/me/terms/accept'), hasLength(1));
            expect(
              find.byKey(const ValueKey('RegistrationSheet')),
              findsOneWidget,
            );
            expect(find.byKey(const ValueKey('LegalTermsSheet')), findsNothing);
            expect(find.text('Step 3 of 6 · Profile photo'), findsOneWidget);
            expect(find.text('Profile photo'), findsNothing);
          },
        );
      },
    );

    testWidgets(
      'Approval status: terms not accepted → Continue setup, with the step',
      (tester) async {
        bigScreen(tester);
        final auth = Get.put(AuthController());
        await auth.ready;
        // The status as the server has it (documents next) — but the terms
        // come first in the one order.
        DriverActivationService.I.status.value = _parse(_status());
        OnboardingService.I.terms.value = false;
        final results = <ActivationAction>[];
        await tester.pumpWidget(
          app(
            Builder(
              builder: (ctx) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    final r = await Navigator.of(ctx).push<ActivationAction>(
                      MaterialPageRoute(
                        builder: (_) =>
                            const ActivationStatusScreen(pollEvery: null),
                      ),
                    );
                    results.add(r ?? ActivationAction.none);
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('Step 2 of 6 · Legal Agreements'), findsOneWidget);
        expect(find.text('Open Documents'), findsNothing);
        await tester.tap(find.text('Continue setup'));
        await tester.pumpAndSettle();
        expect(results, [ActivationAction.continueOnboarding]);
      },
    );

    testWidgets('Approval status: terms accepted → the server\'s next step', (
      tester,
    ) async {
      bigScreen(tester);
      final auth = Get.put(AuthController());
      await auth.ready;
      DriverActivationService.I.status.value = _parse(_status());
      OnboardingService.I.terms.value = true;
      await tester.pumpWidget(
        app(const ActivationStatusScreen(pollEvery: null)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Step 4 of 6 · Documents'), findsOneWidget);
      expect(find.text('Open Documents'), findsOneWidget);
      expect(find.text('Continue setup'), findsNothing);
      expect(find.byKey(const Key('activation-back')), findsNothing);
    });

    testWidgets(
      'rejected documents can be retaken from locked Approval Status',
      (tester) async {
        bigScreen(tester);
        final auth = Get.put(AuthController());
        await auth.ready;
        DriverActivationService.I.status.value = _parse(_status());
        OnboardingService.I.terms.value = true;
        final originalLoader = ActivationStatusScreen.loadActionableDocuments;
        addTearDown(() {
          ActivationStatusScreen.loadActionableDocuments = originalLoader;
        });
        ActivationStatusScreen.loadActionableDocuments = () async => [
          {
            'key': 'driver_license',
            'label': "Driver's licence",
            'uploaded': true,
            'status': 'rejected',
            'rejection_reason': 'The photo is blurry',
          },
        ];

        await tester.pumpWidget(
          app(
            const ActivationStatusScreen(
              pollEvery: null,
              lockUntilActivated: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text("Retake Driver's licence"), findsOneWidget);
        expect(find.text('Open Documents'), findsNothing);
        expect(find.byKey(const ValueKey('RegistrationSheet')), findsNothing);
        expect(find.byKey(const Key('activation-back')), findsNothing);
        await tester.tap(find.text("Retake Driver's licence"));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('doc-guideline-sheet-surface')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Please fix: The photo is blurry'),
          findsOneWidget,
        );
      },
    );

    testWidgets('Approval status: pending review has no Done or back arrow', (
      tester,
    ) async {
      bigScreen(tester);
      final auth = Get.put(AuthController());
      await auth.ready;
      DriverActivationService.I.status.value = _parse(
        _status(
          states: const {
            'license': 'done',
            'documents': 'done',
            'vehicle': 'done',
          },
        ),
      );
      OnboardingService.I.terms.value = true;
      await tester.pumpWidget(
        app(const ActivationStatusScreen(pollEvery: null)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('activation-next-action')), findsNothing);
      expect(find.byKey(const Key('activation-done')), findsNothing);
      expect(find.byKey(const Key('activation-back')), findsNothing);
    });

    testWidgets('Approval status: activated driver can finish to Home', (
      tester,
    ) async {
      bigScreen(tester);
      final auth = Get.put(AuthController());
      await auth.ready;
      DriverActivationService.I.status.value = _parse(
        _status(
          verification: 'approved',
          canGoOnline: true,
          states: const {
            'license': 'done',
            'documents': 'done',
            'vehicle': 'done',
          },
        ),
      );
      OnboardingService.I.terms.value = true;
      final results = <ActivationAction>[];
      await tester.pumpWidget(
        app(
          Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  final result = await Navigator.of(ctx).push<ActivationAction>(
                    MaterialPageRoute(
                      builder: (_) =>
                          const ActivationStatusScreen(pollEvery: null),
                    ),
                  );
                  results.add(result ?? ActivationAction.none);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Go Online'), findsOneWidget);
      await tester.tap(find.byKey(const Key('activation-done')));
      await tester.pumpAndSettle();
      expect(results, [ActivationAction.done]);
    });
  });
}
