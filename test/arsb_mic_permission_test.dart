import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/arsb_mic_permission.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ArsbMicPermission.askOnce (an already-opted-in driver, at rest)', () {
    test('asks the first time, and only the first time', () async {
      var asked = 0;
      Future<bool> ask() async {
        asked++;
        return true;
      }

      expect(await ArsbMicPermission.askOnce(ask: ask), isTrue);
      expect(await ArsbMicPermission.askOnce(ask: ask), isFalse);
      expect(await ArsbMicPermission.askOnce(ask: ask), isFalse);
      expect(asked, 1);
    });

    test('a refusal is remembered too (no nagging every launch)', () async {
      var asked = 0;
      await ArsbMicPermission.askOnce(ask: () async {
        asked++;
        return false;
      });
      await ArsbMicPermission.askOnce(ask: () async {
        asked++;
        return false;
      });
      expect(asked, 1);
    });

    test('never while a ride is on screen, and it asks later instead', () async {
      var asked = 0;
      Future<bool> ask() async {
        asked++;
        return true;
      }

      expect(await ArsbMicPermission.askOnce(isBusy: () => true, ask: ask), isFalse);
      expect(asked, 0);
      expect(await ArsbMicPermission.askOnce(isBusy: () => false, ask: ask), isTrue);
      expect(asked, 1);
    });

    test('a failing prompt does not throw', () async {
      expect(await ArsbMicPermission.askOnce(ask: () async => throw StateError('x')), isFalse);
    });
  });
}
