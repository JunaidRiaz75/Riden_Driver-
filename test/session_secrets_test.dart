// SessionSecrets: secrets live in the keychain/keystore only. A failed
// secure write is not persisted anywhere (no SharedPreferences fallback);
// legacy plain copies are moved on read.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/utils/session_secrets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/device_harness.dart';

const _channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void _breakSecureStorage() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, (call) async {
        throw PlatformException(code: 'keystore', message: 'broken');
      });
}

void main() {
  setUp(() {
    installFakeSecureStorage();
    resetDeviceState();
  });

  test('write stores in the keychain and never in SharedPreferences', () async {
    await SessionSecrets.write(SessionSecrets.accessToken, 'a-1');
    expect(fakeKeychain[SessionSecrets.accessToken], 'a-1');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SessionSecrets.accessToken), isNull);
  });

  test('write drops a stale plain copy', () async {
    resetDeviceState({SessionSecrets.refreshToken: 'old'});
    await SessionSecrets.write(SessionSecrets.refreshToken, 'new');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SessionSecrets.refreshToken), isNull);
    expect(await SessionSecrets.read(SessionSecrets.refreshToken), 'new');
  });

  test('a failed secure write is not persisted in plain text', () async {
    _breakSecureStorage();
    await SessionSecrets.write(SessionSecrets.accessToken, 'a-1');
    await SessionSecrets.write(SessionSecrets.refreshToken, 'r-1');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SessionSecrets.accessToken), isNull);
    expect(prefs.getString(SessionSecrets.refreshToken), isNull);
    expect(await SessionSecrets.read(SessionSecrets.accessToken), isEmpty);
  });

  test('read moves a legacy plain value into the keychain', () async {
    resetDeviceState({SessionSecrets.accessToken: 'legacy'});
    expect(await SessionSecrets.read(SessionSecrets.accessToken), 'legacy');
    expect(fakeKeychain[SessionSecrets.accessToken], 'legacy');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(SessionSecrets.accessToken), isNull);
  });

  test(
    'purgeSavedCredentials deletes the old saved password everywhere',
    () async {
      resetDeviceState({
        SessionSecrets.legacySavedPassword: 'pw',
        SessionSecrets.legacySavedIdentifier: 'a@example.com',
      });
      fakeKeychain[SessionSecrets.legacySavedPassword] = 'pw';
      fakeKeychain[SessionSecrets.legacySavedIdentifier] = 'a@example.com';
      await SessionSecrets.purgeSavedCredentials();
      expect(fakeKeychain, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    },
  );

  test('clear drops the access token too', () async {
    await SessionSecrets.write(SessionSecrets.accessToken, 'a-1');
    await SessionSecrets.write(SessionSecrets.refreshToken, 'r-1');
    await SessionSecrets.clear();
    expect(fakeKeychain, isEmpty);
  });
}
