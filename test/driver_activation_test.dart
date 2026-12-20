// K0-1: new drivers were shown "You Are Approved" and then refused on Go
// Online, because the app read /users/me.is_verified (true from
// registration). Approval now comes only from GET
// /drivers/me/activation-status:
// - the model, the service (200 / 404 old server / failure) and the cached
//   flag (the old `is_approved` cache is ignored);
// - the go-online refusal codes DRIVER_NOT_ACTIVATED /
//   DRIVER_APPLICATION_REJECTED;
// - the review-decision pushes and the fixed document-rejected push;
// - the Approval status screen and Home's banner, against a scripted server.

import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Menu/Document/document_expiry_notice.dart';
import 'package:riden_driver_app/Registration/activation_status_screen.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/features/onboarding/onboarding_service.dart';
import 'package:riden_driver_app/models/driver_activation_status.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';
import 'package:riden_driver_app/services/driver_activation_push.dart';
import 'package:riden_driver_app/services/driver_activation_service.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/activation_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';

const _path = '/drivers/me/activation-status';

Map<String, dynamic> _step(String key, String state, {String? detail}) => {
  'key': key,
  'label': {
    'market': 'City selected',
    'profile_photo': 'Profile photo',
    'license': "Driver's licence number",
    'documents': 'Documents approved',
    'vehicle': 'Vehicle approved',
    'record_check_certificate': 'Background check',
  }[key],
  'done': state == 'done',
  'state': state,
  'detail': ?detail,
};

Map<String, dynamic> _pending({String next = 'documents'}) => {
  'verification_status': 'under_review',
  'can_go_online': false,
  'steps': [
    _step('market', 'done'),
    _step('profile_photo', 'done'),
    _step('license', 'pending', detail: 'We add this from your licence during review.'),
    _step('documents', 'action_needed',
        detail: '1 of 2 approved · 1 needs a new upload'),
    _step('vehicle', 'pending', detail: "We're reviewing your vehicle."),
    _step('record_check_certificate', 'pending'),
  ],
  'next_step': next,
  'message': "There's something for you to do before we can approve your account — see the steps below.",
};

Map<String, dynamic> _approved() => {
  'verification_status': 'verified',
  'can_go_online': true,
  'steps': [for (final k in ['market', 'profile_photo', 'license', 'documents', 'vehicle', 'record_check_certificate']) _step(k, 'done')],
  'next_step': null,
  'message': "You're approved. Tap Go Online whenever you're ready.",
};

Map<String, dynamic> _rejected() => {
  'verification_status': 'rejected',
  'can_go_online': false,
  'steps': [_step('market', 'done')],
  'next_step': null,
  'rejection_reason': 'Licence class not eligible',
  'message': "Your driver application wasn't approved. If you have questions, contact support.",
};

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  late Wire wire;

  setUp(() {
    resetDeviceState();
    Get.reset();
    DriverActivationService.I.reset();
    wire = Wire();
  });
  tearDown(() {
    Get.reset();
    DriverActivationService.I.reset();
  });

  Future<AuthController> signedIn() async {
    final auth = Get.put(AuthController());
    await auth.ready;
    auth.token.value = 'tok';
    return auth;
  }

  // ── model ─────────────────────────────────────────────────────────
  group('DriverActivationStatus.parse', () {
    test('reads the payload; can_go_online must be exactly true', () {
      final s = DriverActivationStatus.parse(_pending())!;
      expect(s.canGoOnline, isFalse);
      expect(s.verificationStatus, 'under_review');
      expect(s.steps.map((e) => e.emoji).join(), '✅✅⏳❌⏳⏳');
      expect(s.nextStepRow!.key, 'documents');
      expect(s.nextStepRow!.needsDriver, isTrue);
      for (final v in ['true', 1, null]) {
        expect(DriverActivationStatus.parse({..._approved(), 'can_go_online': v})!.canGoOnline,
            isFalse, reason: '$v');
      }
      expect(DriverActivationStatus.parse(_approved())!.canGoOnline, isTrue);
      expect(DriverActivationStatus.parse('junk'), isNull);
    });

    test('rejected carries the reason; steps without state fall back on done', () {
      final r = DriverActivationStatus.parse(_rejected())!;
      expect(r.isRejected, isTrue);
      expect(r.rejectionReason, 'Licence class not eligible');
      final old = ActivationStep.parse({'key': 'vehicle', 'label': 'Vehicle', 'done': false})!;
      expect(old.state, ActivationStep.statePending);
      expect(ActivationStep.parse({'key': 'x', 'done': true})!.emoji, '✅');
    });
  });

  // ── service ───────────────────────────────────────────────────────
  group('DriverActivationService against a scripted server', () {
    Future<DriverActivationStatus?> refresh(
      FutureOr<http.Response> Function(http.Request) respond,
    ) => withServer(wire, respond, () async {
      await signedIn();
      return DriverActivationService.I.refresh();
    });

    test('not activated: isApproved false, cached under the new key', () async {
      final s = await refresh((_) => json(_pending()));
      expect(s!.canGoOnline, isFalse);
      expect(Get.find<AuthController>().isApproved.value, isFalse);
      expect(wire.to('GET $_path').single.headers['Authorization'], 'Bearer tok');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(DriverActivationService.prefsKey), isFalse);
    });

    test('activated: isApproved true', () async {
      final s = await refresh((_) => json(_approved()));
      expect(s!.canGoOnline, isTrue);
      expect(Get.find<AuthController>().isApproved.value, isTrue);
      expect(DriverActivationService.I.status.value!.canGoOnline, isTrue);
    });

    test('404 (an older server): not approved — never inferred from is_verified', () async {
      final s = await refresh((req) => req.url.path == _path
          ? json({'detail': 'Not Found'}, 404)
          : json({'is_verified': true}));
      expect(s!.fromServer, isFalse);
      expect(s.canGoOnline, isFalse);
      expect(Get.find<AuthController>().isApproved.value, isFalse);
    });

    test('a failure (500 / offline) changes nothing', () async {
      await refresh((_) => json(_approved()));
      final again = await withServer(wire, (_) => json({'detail': 'boom'}, 500),
          () => DriverActivationService.I.refresh());
      expect(again, isNull);
      expect(Get.find<AuthController>().isApproved.value, isTrue);
      expect(DriverActivationService.I.status.value!.canGoOnline, isTrue);
    });

    test('concurrent refreshes share one request', () async {
      await withServer(wire, (_) => json(_pending()), () async {
        await signedIn();
        await Future.wait([
          DriverActivationService.I.refresh(),
          DriverActivationService.I.refresh(),
        ]);
      });
      expect(wire.to('GET $_path'), hasLength(1));
    });

    test('the old is_approved cache (written from is_verified) is ignored', () async {
      resetDeviceState({'is_approved': true, 'is_logged_in': true});
      final auth = Get.put(AuthController());
      await auth.ready;
      expect(auth.isApproved.value, isFalse);
      resetDeviceState({DriverActivationService.prefsKey: true, 'is_logged_in': true});
      Get.reset();
      final again = Get.put(AuthController());
      await again.ready;
      expect(again.isApproved.value, isTrue);
    });
  });

  // ── AuthController.ensureApprovedForOnline ──────────────────────────
  //
  // The Go Online gate (phone + CarPlay): must re-check with the server
  // every time, never trust a cached `isApproved == true` from an earlier
  // session, and must refuse (stay offline) whenever the server's current
  // answer can't be confirmed at all.
  group('ensureApprovedForOnline', () {
    test('cached true, but the server now says rejected: refused, not stale-true', () async {
      // A driver who was approved last session (cached flag still true
      // on disk) whose documents got rejected since then.
      resetDeviceState({DriverActivationService.prefsKey: true, 'is_logged_in': true});
      final auth = Get.put(AuthController());
      await auth.ready;
      expect(auth.isApproved.value, isTrue, reason: 'stale cache from last session');

      final ok = await withServer(wire, (_) => json(_rejected()), () {
        auth.token.value = 'tok';
        return auth.ensureApprovedForOnline();
      });
      expect(ok, isFalse);
      expect(auth.isApproved.value, isFalse);
      expect(wire.to('GET $_path'), hasLength(1), reason: 'must ask, not trust the cache');
    });

    test('cached true, server confirms approved: still asks, returns true', () async {
      resetDeviceState({DriverActivationService.prefsKey: true, 'is_logged_in': true});
      final auth = Get.put(AuthController());
      await auth.ready;

      final ok = await withServer(wire, (_) => json(_approved()), () {
        auth.token.value = 'tok';
        return auth.ensureApprovedForOnline();
      });
      expect(ok, isTrue);
      expect(wire.to('GET $_path'), hasLength(1), reason: 'checked fresh even though cache agreed');
    });

    test('cached false, server now approves: returns true', () async {
      final auth = await signedIn();
      expect(auth.isApproved.value, isFalse);
      final ok = await withServer(
        wire,
        (_) => json(_approved()),
        () => auth.ensureApprovedForOnline(),
      );
      expect(ok, isTrue);
      expect(auth.isApproved.value, isTrue);
    });

    test('server unreachable (network failure): refused, cache untouched', () async {
      resetDeviceState({DriverActivationService.prefsKey: true, 'is_logged_in': true});
      final auth = Get.put(AuthController());
      await auth.ready;
      expect(auth.isApproved.value, isTrue);

      final ok = await withServer(
        wire,
        (_) => throw Exception('socket closed'),
        () {
          auth.token.value = 'tok';
          return auth.ensureApprovedForOnline();
        },
      );
      // Can't confirm approval right now: the gate must say no, even though
      // the (now unverified) cached flag is still sitting at true.
      expect(ok, isFalse);
      expect(auth.isApproved.value, isTrue, reason: "a failed check doesn't overwrite the cache");
    });

    test('server 500: refused, same as a network failure', () async {
      final auth = await signedIn();
      final ok = await withServer(
        wire,
        (_) => json({'detail': 'boom'}, 500),
        () => auth.ensureApprovedForOnline(),
      );
      expect(ok, isFalse);
    });

    test('404 (server predates the endpoint): refused, not approved', () async {
      final auth = await signedIn();
      final ok = await withServer(
        wire,
        (_) => json({'detail': 'Not Found'}, 404),
        () => auth.ensureApprovedForOnline(),
      );
      expect(ok, isFalse);
      expect(auth.isApproved.value, isFalse);
    });
  });

  // ── go-online refusal ─────────────────────────────────────────────
  group('GoOnlineRefusal: activation codes', () {
    test('DRIVER_NOT_ACTIVATED → a dialog with View status', () {
      final r = GoOnlineRefusal.forbidden(
        '{"detail":{"code":"DRIVER_NOT_ACTIVATED","message":"Your account isn\'t activated yet."}}',
      );
      expect(r.isGate, isTrue);
      expect(r.isActivationRefusal, isTrue);
      expect(r.fix, GoOnlineFix.viewStatus);
      expect(r.fixLabel, 'View status');
      expect(r.message, "Your account isn't activated yet.");
      expect(r.carNotice, "Can't go online: account not activated yet");
    });

    test('DRIVER_APPLICATION_REJECTED → Contact support', () {
      final r = GoOnlineRefusal.forbidden(
        '{"detail":{"code":"DRIVER_APPLICATION_REJECTED","message":""}}',
      );
      expect(r.isGate, isTrue);
      expect(r.fix, GoOnlineFix.contactSupport);
      expect(r.fixLabel, 'Contact support');
      expect(r.message, contains('Contact support'));
    });

    test('the old plain string still shows, with no action', () {
      final r = GoOnlineRefusal.forbidden('{"detail":"Driver account is not verified."}');
      expect(r.isGate, isFalse);
      expect(r.isActivationRefusal, isFalse);
      expect(r.message, 'Driver account is not verified.');
    });
  });

  // ── pushes ────────────────────────────────────────────────────────
  group('review-decision pushes', () {
    final origBusy = DriverActivationPush.isBusy;
    final origNotice = DriverActivationPush.showNotice;
    final origRefresh = DriverActivationPush.refreshStatus;
    final origDocs = DriverActivationPush.refreshDocuments;
    late List<String> opened;
    late List<DocumentExpiryNotice> notices;
    late int refreshed;
    late int docsRefreshed;
    late bool busy;

    setUp(() {
      opened = [];
      notices = [];
      refreshed = 0;
      docsRefreshed = 0;
      busy = false;
      DriverActivationPush.isBusy = () => busy;
      DriverActivationPush.showNotice = notices.add;
      DriverActivationPush.refreshStatus = () async => refreshed++;
      DriverActivationPush.refreshDocuments = () => docsRefreshed++;
      DriverActivationPush.openStatusHook = () {
        opened.add('status');
        return true;
      };
      DriverActivationPush.openDocumentsHook = () {
        opened.add('documents');
        return true;
      };
      NotificationRouter.dispatchPending();
    });
    tearDown(() {
      DriverActivationPush.isBusy = origBusy;
      DriverActivationPush.showNotice = origNotice;
      DriverActivationPush.refreshStatus = origRefresh;
      DriverActivationPush.refreshDocuments = origDocs;
      DriverActivationPush.openStatusHook = null;
      DriverActivationPush.openDocumentsHook = null;
    });

    RemoteMessage push(Map<String, dynamic> data) => RemoteMessage(data: data);

    test('every status type: tap opens the status screen and refreshes', () {
      for (final type in [
        'driver_activated',
        'driver_application_rejected',
        'driver_document_approved',
        'vehicle_approved',
      ]) {
        opened.clear();
        expect(NotificationRouter.handle(push({'type': type}), opened: true), isTrue,
            reason: type);
        expect(opened, ['status'], reason: type);
      }
      expect(refreshed, 4);
      expect(notices, isEmpty);
    });

    test('foreground: a notice with Open, and the status refreshes', () {
      expect(NotificationRouter.handle(push({'type': 'driver_activated'})), isTrue);
      expect(opened, isEmpty);
      expect(refreshed, 1);
      final n = notices.single;
      expect(n.title, "You're approved to drive");
      expect(n.canOpen, isTrue);
      n.onOpen!();
      expect(opened, ['status']);
    });

    test('the fixed rejection push (type) opens Approval Status', () {
      final data = {
        'type': 'driver_document_rejected',
        'action': 'document_rejected',
        'document_type': 'drivers_license',
        'scope': 'driver',
      };
      expect(NotificationRouter.handle(push(data), opened: true), isTrue);
      expect(opened, ['status']);
      expect(docsRefreshed, 1);
      expect(refreshed, 1);
    });

    test('an old rejection payload (action only) is routed too', () {
      final data = {'action': 'document_rejected', 'document_type': 'drivers_license'};
      expect(NotificationRouter.isActivationDecision(data), isTrue);
      expect(NotificationRouter.openFromData(data), isTrue);
      expect(opened, ['status']);
    });

    test('mid-ride: never a takeover, a notice without Open', () {
      busy = true;
      NotificationRouter.handle(push({'type': 'driver_activated'}), opened: true);
      NotificationRouter.handle(push({'type': 'vehicle_approved'}));
      expect(opened, isEmpty);
      expect(notices, hasLength(2));
      expect(notices.every((n) => !n.canOpen), isTrue);
      expect(notices.first.message, contains('after your ride'));
      expect(refreshed, 2);
    });

    test('a cold start is held, then opens the status screen', () {
      NotificationRouter.holdLaunchMessage(push({'type': 'driver_activated'}));
      NotificationRouter.dispatchPending();
      expect(opened, ['status']);
    });

    test('Home not up: the tap still tells the driver', () {
      DriverActivationPush.openStatusHook = null;
      NotificationRouter.handle(
        RemoteMessage(
          data: const {'type': 'driver_application_rejected'},
          notification: const RemoteNotification(
            title: 'Update on your Riden application',
            body: 'We couldn\'t approve your driver application.',
          ),
        ),
        opened: true,
      );
      expect(notices.single.title, 'Update on your Riden application');
    });

    test('unrelated pushes are not ours', () {
      expect(NotificationRouter.isActivationDecision({'type': 'document_expiring'}), isFalse);
      expect(NotificationRouter.isActivationDecision({'type': 'ride_offer'}), isFalse);
      expect(NotificationRouter.isActivationDecision(const {}), isFalse);
    });
  });

  // ── screens ───────────────────────────────────────────────────────
  group('Approval status screen + Home banner', () {
    setUp(() => AppTypography.useGoogleFonts = false);
    tearDown(() => AppTypography.useGoogleFonts = true);

    /// Pumps a launcher button that opens the status screen, records what it
    /// resolved to, with every request answered by [respond].
    Future<List<ActivationAction>> pumpScreen(
      WidgetTester tester,
      FutureOr<http.Response> Function(http.Request) respond,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final results = <ActivationAction>[];
      await withServer(wire, respond, () async {
        OnboardingService.I.terms.value = true;
        await signedIn();
        await tester.pumpWidget(ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (context, child) => GetMaterialApp(
            theme: ThemeData.dark(),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Column(children: [
                  ActivationBanner(onOpen: () {}),
                  TextButton(
                    onPressed: () async {
                      final r = await Navigator.of(ctx).push<ActivationAction>(
                        MaterialPageRoute(
                          builder: (_) => const ActivationStatusScreen(pollEvery: null),
                        ),
                      );
                      results.add(r ?? ActivationAction.none);
                    },
                    child: const Text('open'),
                  ),
                ]),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
      });
      return results;
    }

    testWidgets('not activated: the steps with ✅⏳❌, the next action, no "Approved"',
        (tester) async {
      final results = await pumpScreen(tester, (_) => json(_pending()));
      expect(find.text('Waiting for approval'), findsOneWidget);
      expect(find.text('You Are Approved'), findsNothing);
      for (final k in ['market', 'profile_photo', 'license', 'documents', 'vehicle', 'record_check_certificate']) {
        expect(find.byKey(Key('activation-step-$k')), findsOneWidget, reason: k);
      }
      expect(find.text('❌'), findsOneWidget);
      expect(find.text('1 of 2 approved · 1 needs a new upload'), findsOneWidget);
      expect(find.text('Open Documents'), findsOneWidget);
      await tester.tap(find.text('Open Documents'));
      await tester.pumpAndSettle();
      expect(results, [ActivationAction.openDocuments]);
      expect(wire.stray, isEmpty);
    });

    testWidgets('Phase K: onboarding status and the next step on the screen',
        (tester) async {
      final body = {
        ..._pending(),
        'onboarding_status': 'incomplete',
        'onboarding_step': 'documents',
        'photo_check': null,
      };
      await pumpScreen(tester, (_) => json(body));
      expect(find.text('Onboarding: action needed'), findsOneWidget);
      expect(find.text('Next step: Documents approved'), findsOneWidget);
    });

    testWidgets('Phase K: a photo lock shows the photo check step and its action',
        (tester) async {
      final body = {
        ..._approved(),
        'can_go_online': false,
        'next_step': 'photo_check',
        'photo_check': 'selfie_required',
        'onboarding_status': 'approved',
        'steps': [
          ...(_approved()['steps'] as List),
          {'key': 'photo_check', 'label': 'Photo check', 'done': false,
           'state': 'action_needed', 'detail': 'Take a quick selfie to go online.'},
        ],
      };
      final results = await pumpScreen(tester, (_) => json(body));
      expect(find.text('A quick photo check is needed'), findsOneWidget);
      expect(find.text('Onboarding: approved'), findsOneWidget);
      expect(find.byKey(const Key('activation-step-photo_check')), findsOneWidget);
      await tester.tap(find.text('Take the photo check'));
      await tester.pumpAndSettle();
      expect(results, [ActivationAction.photoCheck]);
    });

    testWidgets('a vehicle to add: Add vehicle', (tester) async {
      final p = _pending(next: 'vehicle');
      (p['steps'] as List)[3] = _step('documents', 'pending');
      (p['steps'] as List)[4] = _step('vehicle', 'action_needed', detail: 'Add your vehicle from Menu › Vehicles.');
      final results = await pumpScreen(tester, (_) => json(p));
      await tester.tap(find.text('Add vehicle'));
      await tester.pumpAndSettle();
      expect(results, [ActivationAction.addVehicle]);
    });

    testWidgets('Item 9 N3: vehicle paperwork opens that vehicle, not "Add vehicle"',
        (tester) async {
      final p = _pending(next: 'vehicle');
      (p['steps'] as List)[3] = _step('documents', 'pending');
      (p['steps'] as List)[4] = {
        ..._step('vehicle', 'action_needed', detail: '1 vehicle document still to upload'),
        'reason': 'documents',
        'vehicle_id': 'veh-1',
      };
      final results = await pumpScreen(tester, (_) => json(p));
      expect(find.text('Add vehicle'), findsNothing);
      await tester.tap(find.text('Upload vehicle documents'));
      await tester.pumpAndSettle();
      expect(results, [ActivationAction.openVehicleDocuments]);
      expect(DriverActivationService.I.status.value?.vehicleStep?.vehicleId, 'veh-1');
    });

    testWidgets('Item 9 #11: bank details are offered but never block', (tester) async {
      Map<String, dynamic> bank() => {
        'key': 'bank_details', 'label': 'Bank details', 'done': false,
        'state': 'action_needed', 'blocking': false,
        'detail': "Needed before your first payout. It doesn't stop you going online.",
      };
      // An approved driver without bank details is still approved.
      final approved = DriverActivationStatus.parse({
        ..._approved(),
        'steps': [...(_approved()['steps'] as List), bank()],
      })!;
      expect(approved.canGoOnline, isTrue);
      expect(approved.bankDetailsNeeded, isTrue);
      expect(approved.bankDetailsStep!.blocking, isFalse);
      expect(approved.effectiveOnboardingStatus, DriverActivationStatus.onboardingApproved);

      final p = _pending();
      (p['steps'] as List).add(bank());
      final results = await pumpScreen(tester, (_) => json(p));
      // One ❌ (documents): the bank step is ℹ️, it holds nothing back.
      expect(find.text('❌'), findsOneWidget);
      expect(find.text('ℹ️'), findsOneWidget);
      // The main action is still the blocking step; bank details sit under it.
      expect(find.text('Open Documents'), findsOneWidget);
      await tester.tap(find.byKey(const Key('activation-bank-details')));
      await tester.pumpAndSettle();
      expect(results, [ActivationAction.bankDetails]);
    });

    testWidgets('rejected: the reason and Contact support', (tester) async {
      final results = await pumpScreen(tester, (_) => json(_rejected()));
      expect(find.text('Application not approved'), findsOneWidget);
      expect(find.text('Reason: Licence class not eligible'), findsOneWidget);
      expect(find.text('Application not approved'), findsWidgets);
      await tester.tap(find.text('Contact support'));
      await tester.pumpAndSettle();
      expect(results, [ActivationAction.contactSupport]);
    });

    testWidgets('"You Are Approved" only when the server flips can_go_online',
        (tester) async {
      var body = _pending();
      final results = await pumpScreen(tester, (_) => json(body));
      expect(find.text('You Are Approved'), findsNothing);
      expect(find.byKey(const Key('activation-banner')), findsNothing); // under the route

      body = _approved();
      await withServer(wire, (_) => json(body), () async {
        // A driver_activated push refreshes the same service.
        await DriverActivationService.I.refresh();
        await tester.pumpAndSettle();
      });
      expect(find.text('You Are Approved'), findsOneWidget);
      await tester.tap(find.text('Go Online').last);
      await tester.pumpAndSettle();
      expect(results, [ActivationAction.goOnline]);
      // Back on the launcher: activated, so no banner.
      expect(find.byKey(const Key('activation-banner')), findsNothing);
    });

    testWidgets('already approved on open: inline, no popup', (tester) async {
      await withServer(wire, (_) => json(_approved()), () async {
        await signedIn();
        await DriverActivationService.I.refresh();
      });
      await pumpScreen(tester, (_) => json(_approved()));
      expect(find.text("You're approved"), findsOneWidget);
      expect(find.text('You Are Approved'), findsNothing);
    });

    testWidgets('server unreachable: an error, never approved', (tester) async {
      await pumpScreen(tester, (_) => json({'detail': 'boom'}, 500));
      expect(find.byKey(const Key('activation-error')), findsOneWidget);
      expect(find.text('You Are Approved'), findsNothing);
    });

    testWidgets('Home banner: only once the server said not activated', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      var taps = 0;
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => MaterialApp(
          home: Scaffold(body: ActivationBanner(onOpen: () => taps++)),
        ),
      ));
      expect(find.byKey(const Key('activation-banner')), findsNothing); // no answer yet
      // 'vehicle', not 'documents': a document action-needed is the red
      // ActivationBlockingPrompt's job now (see the test below), so this
      // banner shows for the other gates, same as before.
      final vehiclePending = _pending(next: 'vehicle');
      (vehiclePending['steps'] as List)[3] = _step('documents', 'pending');
      (vehiclePending['steps'] as List)[4] =
          _step('vehicle', 'action_needed', detail: 'Add your vehicle from Menu › Vehicles.');
      DriverActivationService.I.status.value =
          DriverActivationStatus.parse(vehiclePending);
      await tester.pump();
      expect(find.text('Account not activated yet'), findsOneWidget);
      expect(find.text('Action needed: Vehicle approved'), findsOneWidget);
      await tester.tap(find.byKey(const Key('activation-banner')));
      expect(taps, 1);
      DriverActivationService.I.status.value = DriverActivationStatus.parse(_rejected());
      await tester.pump();
      expect(find.text('Application not approved'), findsOneWidget);
      DriverActivationService.I.status.value = DriverActivationStatus.parse(_approved());
      await tester.pump();
      expect(find.byKey(const Key('activation-banner')), findsNothing);
    });

    testWidgets(
        'Home banner: suppressed while the documents step needs the driver '
        '(the red document banner covers it instead)', (tester) async {
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => MaterialApp(
          home: Scaffold(body: ActivationBanner(onOpen: () {})),
        ),
      ));
      DriverActivationService.I.status.value = DriverActivationStatus.parse(_pending());
      await tester.pump();
      expect(find.byKey(const Key('activation-banner')), findsNothing);
    });
  });
}
