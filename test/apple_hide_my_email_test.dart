// Apple Hide My Email (2026-12-01): Apple only returns the email (real, or
// a Hide My Email relay address like xxxxx@privaterelay.appleid.com) on the
// FIRST authorization for this app; every later signInWithApple() call gets
// null back (see AuthController.signInWithApple's own doc comment). Before
// this fix, `final email = user.email ?? '';` meant a repeat sign-in's null
// blanked out whatever email/relay address was previously cached, until
// refreshProfile() (immediately after) restored it from the backend — but
// only if that network call succeeded. AuthController.resolveAppleEmail is
// the extracted, directly-testable fallback: Apple's value when present,
// otherwise whatever was already cached, never an overwrite with nothing.
//
// Full signInWithApple() isn't unit-testable here: there's no FirebaseAuth/
// AppleAuthProvider mock anywhere in this codebase, and building one from
// scratch is out of scope for this one-line fix (confirmed via
// `grep -rl "signInWithApple\|FirebaseAuth" test/` — zero hits before this
// file). This test covers the exact logic that changed.
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

void main() {
  group('AuthController.resolveAppleEmail', () {
    test('first authorization: Apple returns a real email, use it', () {
      expect(
        AuthController.resolveAppleEmail('driver@icloud.com', ''),
        'driver@icloud.com',
      );
    });

    test('first authorization: Apple returns a Hide My Email relay address, use it', () {
      expect(
        AuthController.resolveAppleEmail(
          'abc123@privaterelay.appleid.com',
          '',
        ),
        'abc123@privaterelay.appleid.com',
      );
    });

    test('repeat sign-in: Apple returns null, fall back to the cached email — never blank it',
        () {
      expect(
        AuthController.resolveAppleEmail(null, 'driver@icloud.com'),
        'driver@icloud.com',
      );
    });

    test('repeat sign-in: Apple returns null, fall back to the cached relay address',
        () {
      expect(
        AuthController.resolveAppleEmail(
          null,
          'abc123@privaterelay.appleid.com',
        ),
        'abc123@privaterelay.appleid.com',
      );
    });

    test('repeat sign-in: Apple returns a (new) real email, that still wins over the cache',
        () {
      // Apple can return the email again if the user re-grants access from
      // Settings; the fresh value should still be preferred over the stale
      // cache, not the other way around.
      expect(
        AuthController.resolveAppleEmail('new@icloud.com', 'old@icloud.com'),
        'new@icloud.com',
      );
    });

    test('very first sign-in ever: nothing cached yet and Apple returns null — stays empty',
        () {
      expect(AuthController.resolveAppleEmail(null, ''), '');
    });
  });
}
