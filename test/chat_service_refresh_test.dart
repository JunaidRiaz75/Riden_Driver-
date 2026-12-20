// An expired access token on the support/ride chat calls: the session is
// refreshed once and the call repeated, instead of the 4 s Instant Support
// poll failing with 401 until something else happened to refresh it.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/chat/chat_service.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/device_harness.dart' show installFakeSecureStorage;

class _RefreshingAuth extends AuthController {
  _RefreshingAuth(this.ok);
  final bool ok;
  int refreshes = 0;

  @override
  Future<bool> refreshToken() async {
    refreshes++;
    if (ok) token.value = 'fresh';
    return ok;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    installFakeSecureStorage();
    SharedPreferences.setMockInitialValues({'auth_token': 'stale', 'user_id': 'driver-1'});
    Get.reset();
  });

  Future<(List<ChatMessage>?, List<String>)> fetch(_RefreshingAuth auth) {
    final seen = <String>[];
    return http.runWithClient(() async {
      Get.put<AuthController>(auth);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      auth.token.value = 'stale';
      final msgs = await ChatService().fetchMessages(ChatService.supportSentinel);
      return (msgs, seen);
    }, () => MockClient((r) async {
          final auth = r.headers['Authorization'] ?? '';
          seen.add(auth);
          if (auth == 'Bearer stale') return http.Response('{"detail":"expired"}', 401);
          return http.Response(jsonEncode([
            {'id': 'm1', 'sender_id': 'admin', 'text': 'hi', 'created_at': '2026-10-23T18:00:00Z'}
          ]), 200);
        }));
  }

  test('401 refreshes the session once and retries with the new token', () async {
    final auth = _RefreshingAuth(true);
    final (msgs, seen) = await fetch(auth);
    expect(auth.refreshes, 1);
    expect(seen, ['Bearer stale', 'Bearer fresh']);
    expect(msgs, isNotNull);
    expect(msgs!.single.text, 'hi');
  });

  test('a refused refresh does not retry and reports a failed fetch', () async {
    final auth = _RefreshingAuth(false);
    final (msgs, seen) = await fetch(auth);
    expect(auth.refreshes, 1);
    expect(seen, ['Bearer stale']);
    expect(msgs, isNull);
  });
}
