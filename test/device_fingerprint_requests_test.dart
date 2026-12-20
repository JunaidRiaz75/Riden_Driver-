// The driver app's sign-in family and token refresh carry `device_fingerprint`
// only while the server flag has it collected; otherwise the key is ABSENT.
// (Booking and payment-hold calls are passenger-app only.)

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/device_controller.dart';
import 'package:riden_driver_app/services/device_fingerprint_service.dart';

import 'device_controller_test.dart' show FakeFlags;
import 'device_fingerprint_service_test.dart'
    show FakeSource, MemoryInstallIdStore;
import 'support/device_harness.dart';

void main() {
  installFakeSecureStorage();
  Get.testMode = true;

  late Wire wire;

  setUp(() {
    resetDeviceState({'refresh_token': 'old-refresh'});
    Get.reset();
    wire = Wire();
  });

  Future<void> setFlag(bool on) async {
    final c = DeviceController(
      flags: FakeFlags(on),
      collector: DeviceFingerprintCollector(
        source: FakeSource(),
        installId: InstallIdProvider(store: MemoryInstallIdStore()),
      ),
    );
    Get.put<DeviceController>(c);
    await c.ensureLoaded();
  }

  Future<void> signIn() async {
    final auth = Get.put(AuthController());
    await withServer(
      wire,
      (req) => json({'detail': 'Incorrect credentials'}, 401),
      () async {
        try {
          await auth.login(email: 'd@x.co', password: 'pw');
        } catch (_) {
          // The error toast needs an Overlay; only the request matters here.
        }
      },
    );
  }

  Future<void> refresh() async {
    final auth = Get.put(AuthController());
    await withServer(
      wire,
      (req) => json({'access_token': 'new', 'refresh_token': 'rt-2'}),
      () => auth.refreshToken(),
    );
  }

  group('POST /auth/login', () {
    test('flag ON: carries device_fingerprint next to the existing fields', () async {
      await setFlag(true);
      await signIn();
      final body = wire.bodyOf(wire.to('POST /auth/login').single);
      expect(body['identifier'], 'd@x.co');
      expect(body['role'], 'driver');
      expect(body['device_id'], isNotEmpty);
      final fp = body['device_fingerprint'] as Map<String, dynamic>;
      expect(fp['platform'], 'android');
      expect(isUuidV4(fp['install_id'] as String), isTrue);
    });

    test('flag OFF: the key is absent', () async {
      await setFlag(false);
      await signIn();
      final body = wire.bodyOf(wire.to('POST /auth/login').single);
      expect(body.containsKey('device_fingerprint'), isFalse);
      expect(body['role'], 'driver');
    });

    test('no DeviceController yet: the key is absent', () async {
      await signIn();
      final body = wire.bodyOf(wire.to('POST /auth/login').single);
      expect(body.containsKey('device_fingerprint'), isFalse);
    });
  });

  group('POST /auth/refresh', () {
    test('flag ON: carried', () async {
      await setFlag(true);
      await refresh();
      final body = wire.bodyOf(wire.to('POST /auth/refresh').single);
      expect(body['refresh_token'], 'old-refresh');
      expect(body['device_fingerprint'], isA<Map>());
    });

    test('flag OFF: absent', () async {
      await setFlag(false);
      await refresh();
      expect(wire.bodyOf(wire.to('POST /auth/refresh').single),
          {'refresh_token': 'old-refresh'});
    });
  });

  // The social-login and OTP-verify calls need a live Firebase user, so they
  // are guarded at the source instead: every POST to a fingerprinted endpoint
  // builds its body through DeviceController.attach.
  group('source guard: fingerprinted endpoints go through attach()', () {
    final endpoints = {
      'loginEndpoint': 2, // interactive + silent re-login
      'socialLoginEndpoint': 2, // Google + Apple
      'verifyOtpEndpoint': 1, // Firebase id-token phone login
      'verifyDeviceEndpoint': 1, // phone step-up after a challenged login
      'verifyDeviceEmailEndpoint': 1, // email fallback for the same challenge
      'refreshTokenEndpoint': 1,
    };
    final authSource = File('lib/controllers/auth_controller.dart').readAsStringSync();

    for (final e in endpoints.entries) {
      test('${e.key}: ${e.value} call site(s) in auth_controller.dart', () {
        final re = RegExp('Uri\\.parse\\(ApiConstants\\.${e.key}\\)');
        final sites = re.allMatches(authSource).toList();
        // The logout/other endpoints are not in this map; every login-family
        // POST must attach within the same request expression.
        final posts = sites.where((m) {
          final before = authSource.substring(
              (m.start - 120).clamp(0, authSource.length), m.start);
          return before.contains('.post(');
        }).toList();
        expect(posts, hasLength(e.value));
        for (final m in posts) {
          final after = authSource.substring(
              m.end, (m.end + 900).clamp(0, authSource.length));
          final nextCall = after.indexOf('http.');
          final window = nextCall == -1 ? after : after.substring(0, nextCall);
          expect(window, contains('DeviceController.attach'),
              reason: 'POST to ${e.key} at offset ${m.start} sends no fingerprint');
        }
      });
    }

    test('the other refresh call site (complaints) goes through AuthController', () {
      // It used to POST /auth/refresh itself; now the one single-flight
      // AuthController.refreshToken() (which attaches) is the only caller.
      // (The Stripe controller that did the same was dead code, removed.)
      for (final f in [
        'lib/controllers/complaint_controller.dart',
      ]) {
        final src = File(f).readAsStringSync();
        expect(src, isNot(contains('ApiConstants.refreshTokenEndpoint')),
            reason: f);
        expect(src, contains('.refreshToken()'), reason: f);
      }
    });
  });
}
