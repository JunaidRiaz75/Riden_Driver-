// Client-side Sign in with Apple revocation before account deletion
// (Guideline 5.1.1(v)): best effort, never blocks the deletion.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/apple_token_revoke.dart';

void main() {
  late List<String> revoked;

  setUp(() {
    revoked = [];
    AppleTokenRevoke.isAppleUser = () => true;
    AppleTokenRevoke.freshCode = () async => 'code-1';
    AppleTokenRevoke.revoke = (c) async => revoked.add(c);
  });

  tearDown(AppleTokenRevoke.resetForTest);

  test('an Apple account revokes with the fresh code', () async {
    expect(await AppleTokenRevoke.beforeDeletion(), isTrue);
    expect(revoked, ['code-1']);
  });

  test('a non-Apple account does nothing', () async {
    AppleTokenRevoke.isAppleUser = () => false;
    expect(await AppleTokenRevoke.beforeDeletion(), isFalse);
    expect(revoked, isEmpty);
  });

  test('a cancelled Apple sheet or a failure never throws', () async {
    AppleTokenRevoke.freshCode = () async => throw Exception('canceled');
    expect(await AppleTokenRevoke.beforeDeletion(), isFalse);
    AppleTokenRevoke.freshCode = () async => null;
    expect(await AppleTokenRevoke.beforeDeletion(), isFalse);
    AppleTokenRevoke.freshCode = () async => 'code-2';
    AppleTokenRevoke.revoke = (_) async => throw Exception('network');
    expect(await AppleTokenRevoke.beforeDeletion(), isFalse);
    expect(revoked, isEmpty);
  });
}
