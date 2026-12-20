// Phase K Item 3 — driver photo verification, driver app side:
// - the three go-online refusal codes (and their car notices);
// - GET /drivers/me/photo-verification parsing, the selfie upload request,
//   an older server's 404;
// - live capture only (front camera, never the gallery);
// - the Photo check screen's states;
// - the pushes, including "never mid-ride".

import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:riden_driver_app/Menu/Document/document_expiry_notice.dart';
import 'package:riden_driver_app/models/go_online_refusal.dart';
import 'package:riden_driver_app/models/photo_verification_status.dart';
import 'package:riden_driver_app/screens/photo_check/photo_check_screen.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/services/photo_verification_push.dart';
import 'package:riden_driver_app/services/photo_verification_repository.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
);
final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A]);

String _forbidden(Map<String, dynamic> detail) => jsonEncode({'detail': detail});

Map<String, dynamic> _statusBody({
  String state = 'selfie_required',
  bool enabled = true,
  String? suspendedReason,
  Map<String, dynamic>? verification,
}) => {
  'enabled': enabled,
  'state': state,
  'suspended': state == 'suspended',
  'suspended_reason': suspendedReason,
  'last_verified_at': '2026-10-01T18:00:00Z',
  'failures': 0,
  'max_failures': 2,
  'timeout_minutes': 5,
  'verification': verification,
};

Map<String, dynamic> _check({
  String id = 'v1',
  String status = 'challenged',
  String? expiresAt = '2026-10-10T16:43:25.326Z',
  String? decisionReason,
}) => {
  'id': id,
  'status': status,
  'challenged_at': '2026-10-10T16:38:25.326Z',
  'expires_at': expiresAt,
  'submitted_at': null,
  'reviewed_at': null,
  'decision_reason': decisionReason,
};

PhotoVerificationFetch _ok(Map<String, dynamic> body) =>
    PhotoVerificationFetch.ok(PhotoVerificationStatus.parse(body));

class _FakeRepo extends PhotoVerificationRepository {
  _FakeRepo(this.fetches, {this.upload});
  final List<PhotoVerificationFetch> fetches;
  SelfieUploadResult? upload;
  int fetchCount = 0;
  final uploads = <(String, Uint8List)>[];

  @override
  Future<PhotoVerificationFetch> fetch() async {
    final i = fetchCount < fetches.length ? fetchCount : fetches.length - 1;
    fetchCount++;
    return fetches[i];
  }

  @override
  Future<SelfieUploadResult> uploadSelfie(String id, Uint8List bytes) async {
    uploads.add((id, bytes));
    return upload ?? const SelfieUploadResult(SelfieUploadOutcome.failed);
  }
}

void main() {
  // ── refusals ────────────────────────────────────────────────────────
  group('go-online refusal codes', () {
    test('PHOTO_VERIFICATION_REQUIRED: a selfie is due, with the check', () {
      final r = GoOnlineRefusal.forbidden(
        _forbidden({
          'code': 'PHOTO_VERIFICATION_REQUIRED',
          'message':
              "Take a quick selfie to confirm it's you before going online.",
          'verification_id': '6716f0c2a1b2c3d4e5f60789',
          'expires_at': '2026-10-10T16:43:25.326Z',
        }),
      );
      expect(r.code, GoOnlineRefusal.photoVerificationRequired);
      expect(r.isGate, isTrue);
      expect(r.isPhotoVerification, isTrue);
      expect(r.needsSelfie, isTrue);
      expect(r.isPhotoUnderReview, isFalse);
      expect(r.verificationId, '6716f0c2a1b2c3d4e5f60789');
      expect(r.expiresAt, DateTime.utc(2026, 10, 10, 16, 43, 25, 326));
      expect(r.fix, GoOnlineFix.photoCheck);
      expect(r.fixLabel, 'Take selfie');
      expect(r.message, contains('quick selfie'));
      expect(r.carNotice, contains('selfie on your phone'));
    });

    test('PHOTO_VERIFICATION_PENDING (challenged): open the selfie screen', () {
      final r = GoOnlineRefusal.forbidden(
        _forbidden({
          'code': 'PHOTO_VERIFICATION_PENDING',
          'message': 'Finish your photo verification to go online.',
          'verification_id': 'v1',
          'status': 'challenged',
          'expires_at': '2026-10-10T16:43:25.326Z',
        }),
      );
      expect(r.needsSelfie, isTrue);
      expect(r.verificationStatus, 'challenged');
      expect(r.fix, GoOnlineFix.photoCheck);
      expect(r.carNotice, contains('finish the selfie'));
    });

    test('PHOTO_VERIFICATION_PENDING (submitted): "We\'re reviewing your photo"', () {
      final r = GoOnlineRefusal.forbidden(
        _forbidden({
          'code': 'PHOTO_VERIFICATION_PENDING',
          'message':
              "Your selfie is being reviewed. You can go online once it's approved.",
          'verification_id': 'v1',
          'status': 'submitted',
          'expires_at': null,
        }),
      );
      expect(r.isPhotoUnderReview, isTrue);
      expect(r.needsSelfie, isFalse);
      expect(r.dialogTitle, "We're reviewing your photo");
      expect(r.message, contains('being reviewed'));
      expect(r.expiresAt, isNull);
      expect(r.fix, GoOnlineFix.none);
      expect(r.fixLabel, isNull);
      expect(r.carNotice, contains('being reviewed'));
    });

    test('PHOTO_VERIFICATION_SUSPENDED: words by reason + Contact support', () {
      for (final reason in ['timeout', 'rejected']) {
        final r = GoOnlineRefusal.forbidden(
          _forbidden({
            'code': 'PHOTO_VERIFICATION_SUSPENDED',
            'message': 'Going online is paused until our team reviews your '
                'photo verification. Contact support.',
            'reason': reason,
          }),
        );
        expect(r.reason, reason);
        expect(r.needsSelfie, isFalse);
        expect(r.message, photoSuspendedMessage(reason));
        expect(r.dialogTitle, 'Going online is paused');
        expect(r.fix, GoOnlineFix.contactSupport);
        expect(r.fixLabel, 'Contact support');
        expect(r.carNotice, contains('contact support'));
      }
      expect(photoSuspendedMessage('timeout'), contains("wasn't finished in time"));
      expect(photoSuspendedMessage('rejected'), contains('profile photo'));
    });

    test('an unknown reason keeps the server message', () {
      final r = GoOnlineRefusal.forbidden(
        _forbidden({
          'code': 'PHOTO_VERIFICATION_SUSPENDED',
          'message': 'Paused. Contact support.',
          'reason': 'other',
        }),
      );
      expect(r.message, 'Paused. Contact support.');
    });

    test('the other codes are unchanged', () {
      final r = GoOnlineRefusal.forbidden(
        _forbidden({'code': 'NO_PRIMARY_VEHICLE', 'message': 'Add one.'}),
      );
      expect(r.isPhotoVerification, isFalse);
      expect(r.needsSelfie, isFalse);
      expect(r.dialogTitle, "You can't go online yet");
      expect(r.fix, GoOnlineFix.addVehicle);
    });
  });

  // ── model + repository ──────────────────────────────────────────────
  group('PhotoVerificationStatus.parse', () {
    test('reads the GET body', () {
      final s = PhotoVerificationStatus.parse(
        _statusBody(verification: _check()),
      );
      expect(s.enabled, isTrue);
      expect(s.state, PhotoVerificationState.selfieRequired);
      expect(s.openCheck?.id, 'v1');
      expect(s.openCheck?.expiresAt, DateTime.utc(2026, 10, 10, 16, 43, 25, 326));
      expect(s.maxFailures, 2);
      expect(s.timeoutMinutes, 5);
      expect(s.lastVerifiedAt, DateTime.utc(2026, 10, 1, 18));
    });

    test('states, the lock reason and a rejected last check', () {
      expect(
        PhotoVerificationStatus.parse(_statusBody(state: 'pending_review')).state,
        PhotoVerificationState.pendingReview,
      );
      final locked = PhotoVerificationStatus.parse(
        _statusBody(state: 'suspended', suspendedReason: 'timeout'),
      );
      expect(locked.state, PhotoVerificationState.suspended);
      expect(locked.suspendedReason, 'timeout');
      final rejected = PhotoVerificationStatus.parse(
        _statusBody(
          state: 'clear',
          verification: _check(status: 'rejected', decisionReason: 'Face not visible'),
        ),
      );
      expect(rejected.lastRejected, isTrue);
      expect(rejected.openCheck, isNull);
      expect(rejected.verification?.decisionReason, 'Face not visible');
      expect(PhotoVerificationStatus.parse(null).state, PhotoVerificationState.clear);
    });
  });

  group('PhotoVerificationRepository', () {
    test('GET: 200 parses, 404 (older server) hides, anything else failed', () async {
      Uri? asked;
      final ok = await PhotoVerificationRepository(
        get: (u) async {
          asked = u;
          return http.Response(jsonEncode(_statusBody()), 200);
        },
      ).fetch();
      expect(asked!.path, endsWith('/drivers/me/photo-verification'));
      expect(ok.ok, isTrue);
      expect(ok.hidden, isFalse);

      final old = await PhotoVerificationRepository(
        get: (_) async => http.Response('{"detail":"Not Found"}', 404),
      ).fetch();
      expect(old.unsupported, isTrue);
      expect(old.hidden, isTrue);

      final off = await PhotoVerificationRepository(
        get: (_) async => http.Response(jsonEncode(_statusBody(enabled: false, state: 'clear')), 200),
      ).fetch();
      expect(off.hidden, isTrue);

      for (final res in [
        () async => http.Response('oops', 500),
        () async => throw const FormatException('offline'),
      ]) {
        final f = await PhotoVerificationRepository(get: (_) => res()).fetch();
        expect(f.ok, isFalse);
        expect(f.unsupported, isFalse);
      }
    });

    test('upload: multipart `file`, the right path, type from the bytes', () async {
      http.MultipartRequest? sent;
      final repo = PhotoVerificationRepository(
        send: (build) async {
          sent = build();
          return http.Response(
            jsonEncode(_statusBody(
              state: 'pending_review',
              verification: _check(status: 'submitted', expiresAt: null),
            )),
            200,
          );
        },
      );
      final r = await repo.uploadSelfie('v1', _jpeg);
      expect(r.outcome, SelfieUploadOutcome.sent);
      expect(r.status?.state, PhotoVerificationState.pendingReview);
      expect(sent!.method, 'POST');
      expect(sent!.url.path, endsWith('/drivers/me/photo-verification/v1/selfie'));
      expect(sent!.files.single.field, 'file');
      expect(sent!.files.single.contentType.mimeType, 'image/jpeg');
      expect(sent!.files.single.filename, 'selfie.jpg');

      await repo.uploadSelfie('v1', Uint8List.fromList(_png));
      expect(sent!.files.single.contentType.mimeType, 'image/png');
    });

    test('upload: anything that is not JPEG/PNG never leaves the phone', () async {
      var calls = 0;
      final repo = PhotoVerificationRepository(
        send: (_) async {
          calls++;
          return http.Response('', 200);
        },
      );
      expect(
        (await repo.uploadSelfie('v1', Uint8List.fromList([1, 2, 3, 4]))).outcome,
        SelfieUploadOutcome.badImage,
      );
      expect((await repo.uploadSelfie('v1', Uint8List(0))).outcome, SelfieUploadOutcome.badImage);
      expect(calls, 0);
    });

    test('upload: the error codes', () async {
      Future<SelfieUploadOutcome> answer(int status, Map<String, dynamic> detail) async =>
          (await PhotoVerificationRepository(
            send: (_) async => http.Response(_forbidden(detail), status),
          ).uploadSelfie('v1', _jpeg))
              .outcome;
      expect(await answer(404, {'code': 'PHOTO_VERIFICATION_DISABLED'}), SelfieUploadOutcome.disabled);
      expect(await answer(404, {'code': 'PHOTO_VERIFICATION_NOT_FOUND'}), SelfieUploadOutcome.notFound);
      expect(await answer(409, {'code': 'PHOTO_VERIFICATION_EXPIRED'}), SelfieUploadOutcome.expired);
      expect(await answer(409, {'code': 'PHOTO_VERIFICATION_NOT_OPEN', 'status': 'submitted'}),
          SelfieUploadOutcome.notOpen);
      expect(await answer(400, {'code': 'SELFIE_EMPTY'}), SelfieUploadOutcome.badImage);
      expect(await answer(503, {}), SelfieUploadOutcome.failed);
      final thrown = await PhotoVerificationRepository(
        send: (_) async => throw const FormatException('offline'),
      ).uploadSelfie('v1', _jpeg);
      expect(thrown.outcome, SelfieUploadOutcome.failed);
    });
  });

  // ── live capture only ───────────────────────────────────────────────
  group('live capture only', () {
    test('the selfie comes from the FRONT camera, never the gallery', () async {
      final asked = <(ImageSource, CameraDevice)>[];
      final bytes = await captureLiveSelfie(
        pick: ({
          required ImageSource source,
          double? maxWidth,
          int? imageQuality,
          CameraDevice preferredCameraDevice = CameraDevice.rear,
        }) async {
          asked.add((source, preferredCameraDevice));
          return XFile.fromData(_jpeg, mimeType: 'image/jpeg');
        },
      );
      expect(asked, [(ImageSource.camera, CameraDevice.front)]);
      expect(selfieSource, ImageSource.camera);
      expect(bytes, _jpeg);
    });

    test('backing out of the camera sends nothing', () async {
      final bytes = await captureLiveSelfie(
        pick: ({
          required ImageSource source,
          double? maxWidth,
          int? imageQuality,
          CameraDevice preferredCameraDevice = CameraDevice.rear,
        }) async => null,
      );
      expect(bytes, isNull);
    });
  });

  // ── the screen ──────────────────────────────────────────────────────
  group('Photo check screen', () {
    setUp(() => AppTypography.useGoogleFonts = false);
    tearDown(() => AppTypography.useGoogleFonts = true);

    final now = DateTime.utc(2026, 10, 10, 16, 40, 0);

    /// Opens the screen from a launcher; returns what it resolved to.
    Future<List<PhotoCheckResult>> pump(
      WidgetTester tester,
      _FakeRepo repo, {
      SelfieCapture? capture,
      String? verificationId,
      DateTime? expiresAt,
    }) async {
      tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final results = <PhotoCheckResult>[];
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  final r = await Navigator.of(ctx).push<PhotoCheckResult>(
                    MaterialPageRoute(
                      builder: (_) => PhotoCheckScreen(
                        repository: repo,
                        capture: capture ?? () async => Uint8List.fromList(_png),
                        verificationId: verificationId,
                        expiresAt: expiresAt,
                        clock: () => now,
                        tick: null,
                      ),
                    ),
                  );
                  results.add(r ?? PhotoCheckResult.none);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return results;
    }

    testWidgets('selfie required: oval guide, countdown, camera only, preview, retake, send',
        (tester) async {
      final repo = _FakeRepo(
        [_ok(_statusBody(verification: _check()))],
        upload: SelfieUploadResult(
          SelfieUploadOutcome.sent,
          status: PhotoVerificationStatus.parse(_statusBody(
            state: 'pending_review',
            verification: _check(status: 'submitted', expiresAt: null),
          )),
        ),
      );
      var shots = 0;
      await pump(tester, repo, capture: () async {
        shots++;
        return Uint8List.fromList(_png);
      });
      expect(find.byKey(const Key('photo-check-selfie-required')), findsOneWidget);
      expect(find.byKey(const Key('photo-check-oval')), findsOneWidget);
      // 16:43:25 due, 16:40:00 now.
      expect(find.text('Time left to send: 3:25'), findsOneWidget);
      // No gallery path on screen.
      expect(find.textContaining(RegExp('gallery|library|upload', caseSensitive: false)),
          findsNothing);
      expect(find.byKey(const Key('photo-check-send')), findsNothing);

      await tester.tap(find.byKey(const Key('photo-check-take')));
      await tester.pumpAndSettle();
      expect(shots, 1);
      expect(find.byKey(const Key('photo-check-preview')), findsOneWidget);
      await tester.tap(find.byKey(const Key('photo-check-retake')));
      await tester.pumpAndSettle();
      expect(shots, 2);

      await tester.tap(find.byKey(const Key('photo-check-send')));
      await tester.pumpAndSettle();
      expect(repo.uploads.single.$1, 'v1');
      expect(repo.uploads.single.$2, _png);
      expect(find.byKey(const Key('photo-check-pending')), findsOneWidget);
      expect(find.text("We're reviewing your photo"), findsOneWidget);
    });

    testWidgets('a failed send keeps the photo to try again', (tester) async {
      final repo = _FakeRepo([_ok(_statusBody(verification: _check()))]);
      await pump(tester, repo);
      await tester.tap(find.byKey(const Key('photo-check-take')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-check-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photo-check-inline-error')), findsOneWidget);
      expect(find.byKey(const Key('photo-check-send')), findsOneWidget);
    });

    testWidgets('too late: the server says expired, the screen shows the lock',
        (tester) async {
      final repo = _FakeRepo(
        [
          _ok(_statusBody(verification: _check())),
          _ok(_statusBody(state: 'suspended', suspendedReason: 'timeout',
              verification: _check(status: 'expired'))),
        ],
        upload: const SelfieUploadResult(SelfieUploadOutcome.expired),
      );
      final results = await pump(tester, repo);
      await tester.tap(find.byKey(const Key('photo-check-take')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-check-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photo-check-suspended')), findsOneWidget);
      expect(find.text(photoSuspendedMessage('timeout')), findsOneWidget);
      await tester.tap(find.byKey(const Key('photo-check-action')));
      await tester.pumpAndSettle();
      expect(results, [PhotoCheckResult.contactSupport]);
    });

    testWidgets('time is up: no camera any more', (tester) async {
      final repo = _FakeRepo([
        _ok(_statusBody(verification: _check(expiresAt: '2026-10-10T16:39:00Z'))),
      ]);
      await pump(tester, repo);
      expect(find.byKey(const Key('photo-check-time-up')), findsOneWidget);
      expect(find.byKey(const Key('photo-check-take')), findsNothing);
    });

    testWidgets('pending review', (tester) async {
      final repo = _FakeRepo([
        _ok(_statusBody(state: 'pending_review',
            verification: _check(status: 'submitted', expiresAt: null))),
      ]);
      final results = await pump(tester, repo);
      expect(find.byKey(const Key('photo-check-pending')), findsOneWidget);
      expect(find.byKey(const Key('photo-check-take')), findsNothing);
      await tester.tap(find.byKey(const Key('photo-check-action')));
      await tester.pumpAndSettle();
      expect(results, [PhotoCheckResult.none]);
    });

    testWidgets('suspended after rejections: the reason\'s words', (tester) async {
      final repo = _FakeRepo([
        _ok(_statusBody(state: 'suspended', suspendedReason: 'rejected')),
      ]);
      await pump(tester, repo);
      expect(find.text(photoSuspendedMessage('rejected')), findsOneWidget);
      expect(find.text('Contact support'), findsOneWidget);
    });

    testWidgets('clear: verified, Go Online', (tester) async {
      final repo = _FakeRepo([
        _ok(_statusBody(state: 'clear', verification: _check(status: 'approved'))),
      ]);
      final results = await pump(tester, repo);
      expect(find.byKey(const Key('photo-check-clear')), findsOneWidget);
      await tester.tap(find.byKey(const Key('photo-check-action')));
      await tester.pumpAndSettle();
      expect(results, [PhotoCheckResult.goOnline]);
    });

    testWidgets('last one rejected: the reason, Go Online asks again', (tester) async {
      final repo = _FakeRepo([
        _ok(_statusBody(state: 'clear',
            verification: _check(status: 'rejected', decisionReason: 'Face not visible'))),
      ]);
      await pump(tester, repo);
      expect(find.byKey(const Key('photo-check-rejected')), findsOneWidget);
      expect(find.textContaining('Reason: Face not visible.'), findsOneWidget);
    });

    testWidgets('older server (404): nothing to do', (tester) async {
      final repo = _FakeRepo([const PhotoVerificationFetch.unsupported()]);
      await pump(tester, repo, verificationId: 'v1');
      expect(find.byKey(const Key('photo-check-not-needed')), findsOneWidget);
      expect(find.byKey(const Key('photo-check-take')), findsNothing);
    });

    testWidgets('server unreachable but the refusal named the check: still capturable',
        (tester) async {
      final repo = _FakeRepo(
        [const PhotoVerificationFetch.failed()],
        upload: SelfieUploadResult(
          SelfieUploadOutcome.sent,
          status: PhotoVerificationStatus.parse(_statusBody(state: 'pending_review')),
        ),
      );
      await pump(tester, repo,
          verificationId: 'v9', expiresAt: DateTime.utc(2026, 10, 10, 16, 42));
      expect(find.text('Time left to send: 2:00'), findsOneWidget);
      await tester.tap(find.byKey(const Key('photo-check-take')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-check-send')));
      await tester.pumpAndSettle();
      expect(repo.uploads.single.$1, 'v9');
      expect(find.byKey(const Key('photo-check-pending')), findsOneWidget);
    });

    testWidgets('unreachable with no check known: an error and Try again', (tester) async {
      final repo = _FakeRepo([
        const PhotoVerificationFetch.failed(),
        _ok(_statusBody(state: 'clear')),
      ]);
      await pump(tester, repo);
      expect(find.byKey(const Key('photo-check-error')), findsOneWidget);
      await tester.tap(find.byKey(const Key('photo-check-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photo-check-clear')), findsOneWidget);
    });

    testWidgets('a push re-reads the server', (tester) async {
      final repo = _FakeRepo([
        _ok(_statusBody(state: 'pending_review')),
        _ok(_statusBody(state: 'clear', verification: _check(status: 'approved'))),
      ]);
      await pump(tester, repo);
      expect(PhotoCheckScreen.isShowing, isTrue);
      PhotoVerificationPush.changes.value++;
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photo-check-clear')), findsOneWidget);
    });
  });

  // ── pushes ──────────────────────────────────────────────────────────
  group('photo-verification pushes', () {
    late bool busy;
    late List<DocumentExpiryNotice> notices;
    late List<(String?, DateTime?)> opened;
    late bool canOpen;
    final origBusy = PhotoVerificationPush.isBusy;
    final origNotice = PhotoVerificationPush.showNotice;

    setUp(() {
      busy = false;
      canOpen = true;
      notices = [];
      opened = [];
      PhotoVerificationPush.resetForTest();
      PhotoVerificationPush.isBusy = () => busy;
      PhotoVerificationPush.showNotice = notices.add;
      PhotoVerificationPush.openScreenHook = ({verificationId, expiresAt}) {
        if (!canOpen) return false;
        opened.add((verificationId, expiresAt));
        return true;
      };
    });
    tearDown(() {
      PhotoVerificationPush.resetForTest();
      PhotoVerificationPush.isBusy = origBusy;
      PhotoVerificationPush.showNotice = origNotice;
      PhotoVerificationPush.openScreenHook = null;
    });

    const challenge = {
      'type': 'photo_verification_challenge',
      'verification_id': 'v1',
      'expires_at': '2026-10-10T16:43:25.326Z',
    };

    test('a challenge opens the Photo check screen', () {
      final before = PhotoVerificationPush.changes.value;
      expect(NotificationRouter.handle(const RemoteMessage(data: challenge)), isTrue);
      expect(opened, [('v1', DateTime.utc(2026, 10, 10, 16, 43, 25, 326))]);
      expect(notices, isEmpty);
      expect(PhotoVerificationPush.changes.value, before + 1);
    });

    test('NEVER mid-ride: nothing shows, then a banner once the trip is over', () {
      busy = true;
      expect(NotificationRouter.handle(const RemoteMessage(data: challenge)), isTrue);
      expect(opened, isEmpty);
      expect(notices, isEmpty);
      expect(PhotoVerificationPush.hasDeferredChallenge, isTrue);
      // A tap on it mid-ride doesn't open it either.
      NotificationRouter.handle(const RemoteMessage(data: challenge), opened: true);
      expect(opened, isEmpty);
      expect(PhotoVerificationPush.flushDeferred(), isFalse);
      expect(notices, isEmpty);

      busy = false;
      expect(PhotoVerificationPush.flushDeferred(), isTrue);
      expect(opened, isEmpty, reason: 'a banner, not a takeover');
      expect(notices.single.title, 'Photo check needed');
      expect(notices.single.canOpen, isTrue);
      notices.single.onOpen!();
      expect(opened.single.$1, 'v1');
      expect(PhotoVerificationPush.hasDeferredChallenge, isFalse);
      expect(PhotoVerificationPush.flushDeferred(), isFalse);
    });

    test('a challenge with no Home to open it: a notice', () {
      canOpen = false;
      NotificationRouter.handle(const RemoteMessage(data: challenge));
      expect(notices.single.title, 'Photo check');
    });

    test('approved: "You\'re verified — you can go online"', () {
      NotificationRouter.handle(const RemoteMessage(
          data: {'type': 'photo_verification_approved', 'verification_id': 'v1'}));
      expect(notices.single.message, "You're verified — you can go online.");
      expect(opened, isEmpty);
    });

    test('rejected: the reason and a retry, or the lock', () {
      NotificationRouter.handle(const RemoteMessage(data: {
        'type': 'photo_verification_rejected',
        'verification_id': 'v1',
        'reason': 'Face not visible',
        'suspended': 'false',
      }));
      expect(notices.last.message, contains('Reason: Face not visible.'));
      expect(notices.last.message, contains('Tap Go Online to take a new selfie.'));
      NotificationRouter.handle(const RemoteMessage(data: {
        'type': 'photo_verification_rejected',
        'verification_id': 'v1',
        'reason': 'Different person',
        'suspended': 'true',
      }));
      expect(notices.last.message, contains(photoSuspendedMessage('rejected')));
    });

    test('expired: the timeout lock', () {
      NotificationRouter.handle(const RemoteMessage(
          data: {'type': 'photo_verification_expired', 'verification_id': 'v1'}));
      expect(notices.single.title, 'Photo check timed out');
      expect(notices.single.message, photoSuspendedMessage('timeout'));
    });

    test('cleared: refreshes, and drops a held-back challenge', () {
      busy = true;
      NotificationRouter.handle(const RemoteMessage(data: challenge));
      final before = PhotoVerificationPush.changes.value;
      NotificationRouter.handle(const RemoteMessage(
          data: {'type': 'photo_verification_cleared', 'require_new_check': 'true'}));
      expect(PhotoVerificationPush.changes.value, before + 1);
      expect(PhotoVerificationPush.hasDeferredChallenge, isFalse);
      expect(notices.single.message, contains('quick selfie'));
      expect(notices.single.canOpen, isFalse, reason: 'mid-ride: no Open');
    });

    test('a decision tapped (not on a ride) opens the screen', () {
      NotificationRouter.handle(
        const RemoteMessage(
            data: {'type': 'photo_verification_approved', 'verification_id': 'v1'}),
        opened: true,
      );
      expect(opened.single.$1, 'v1');
      expect(notices, isEmpty);
    });

    test('a decision mid-ride: a notice, no Open, never the screen', () {
      busy = true;
      NotificationRouter.handle(
        const RemoteMessage(
            data: {'type': 'photo_verification_expired', 'verification_id': 'v1'}),
        opened: true,
      );
      expect(opened, isEmpty);
      expect(notices.single.canOpen, isFalse);
      expect(notices.single.message, contains('after your ride'));
    });

    test('a bell tap routes the same way', () {
      expect(NotificationRouter.openFromData(Map<String, dynamic>.from(challenge)), isTrue);
      expect(opened.single.$1, 'v1');
    });

    test('other kinds are not ours', () {
      expect(PhotoVerificationPush.isKind('photo_verification_submitted'), isFalse);
      expect(
        PhotoVerificationPush.handle(kind: 'tip_received', data: const {}, opened: false),
        isFalse,
      );
    });
  });
}
