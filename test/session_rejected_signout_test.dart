// A refused refresh signs the driver out, whichever call found it (2026-11-27:
// a phone whose session was replaced kept polling support chat, Thrust zones
// and document requests with 401s for hours because only the online ride poll
// signed out).
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/session_secrets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/device_harness.dart' show installFakeSecureStorage;

class _Auth extends AuthController {
  int signOuts = 0;
  String? title;

  @override
  Future<void> endRejectedSession() async {
    signOuts++;
    title = sessionEndedTitle;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    installFakeSecureStorage();
    SharedPreferences.setMockInitialValues({'user_id': 'driver-1'});
    Get.reset();
    await SessionSecrets.write(SessionSecrets.refreshToken, 'rt-old');
  });

  Future<(_Auth, bool)> refreshWith(http.Response Function() reply) {
    return http.runWithClient(() async {
      final auth = _Auth();
      Get.put<AuthController>(auth);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final ok = await auth.refreshToken();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return (auth, ok);
    }, () => MockClient((_) async => reply()));
  }

  test('signed in on another phone: one sign-out with that reason', () async {
    final (auth, ok) = await refreshWith(() => http.Response(
        '{"detail":{"code":"AUTH_SESSION_REPLACED","message":"x"}}', 401));
    expect(ok, isFalse);
    expect(auth.lastRefreshRejected, isTrue);
    expect(auth.signOuts, 1);
    expect(auth.title, 'Signed in on another phone');
  });

  test('any other refusal also signs out, with the generic message', () async {
    final (auth, _) = await refreshWith(
        () => http.Response('{"detail":"Session expired, please log in again."}', 401));
    expect(auth.signOuts, 1);
    expect(auth.title, 'Session Expired');
  });

  test('no signal or a server error keeps the session', () async {
    final (auth, _) = await refreshWith(() => http.Response('oops', 503));
    expect(auth.lastRefreshRejected, isFalse);
    expect(auth.signOuts, 0);
  });

  test('a successful refresh never signs out', () async {
    final (auth, ok) = await refreshWith(() => http.Response(
        '{"access_token":"new","refresh_token":"rt-new"}', 200));
    expect(ok, isTrue);
    expect(auth.signOuts, 0);
  });
}
