// One phone per driver account (backend 2026-11-27): a refresh refused with
// AUTH_SESSION_REPLACED signs this phone out with "signed in on another
// phone" instead of the generic "session expired".
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

void main() {
  test('reads detail.code from the refresh refusal', () {
    expect(
      AuthController.errorCodeOf(
        '{"detail":{"code":"AUTH_SESSION_REPLACED","message":"…"}}',
      ),
      'AUTH_SESSION_REPLACED',
    );
    expect(AuthController.errorCodeOf('{"detail":"Session expired"}'), isNull);
    expect(AuthController.errorCodeOf('not json'), isNull);
  });
}
