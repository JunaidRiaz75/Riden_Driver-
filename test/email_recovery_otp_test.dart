import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:riden_driver_app/services/email_recovery_service.dart';

void main() {
  test('send uses the registered email payload', () async {
    late http.Request request;
    await http.runWithClient(
      () async {
        final result = await sendRecoveryEmailOtp('driver@example.com');
        expect(result.ok, isTrue);
      },
      () => MockClient((r) async {
        request = r;
        return http.Response(jsonEncode({'message': 'sent'}), 200);
      }),
    );
    expect(request.method, 'POST');
    expect(request.url.path, '/auth/recovery/email/send');
    expect(jsonDecode(request.body), {'email': 'driver@example.com'});
  });

  test('verify uses email and code payload', () async {
    late http.Request request;
    await http.runWithClient(
      () async {
        final result = await verifyRecoveryEmailOtp(
          'driver@example.com',
          '123456',
        );
        expect(result.ok, isTrue);
        expect(result.recoveryToken, 'recovery-token');
      },
      () => MockClient((r) async {
        request = r;
        return http.Response(
          jsonEncode({'recovery_token': 'recovery-token'}),
          200,
        );
      }),
    );
    expect(request.method, 'POST');
    expect(request.url.path, '/auth/recovery/email/verify');
    expect(jsonDecode(request.body), {
      'email': 'driver@example.com',
      'code': '123456',
    });
  });

  test('invalid code is returned to the screen', () async {
    await http.runWithClient(
      () async {
        final result = await verifyRecoveryEmailOtp(
          'driver@example.com',
          '000000',
        );
        expect(result.ok, isFalse);
        expect(result.message, 'bad code');
      },
      () => MockClient(
        (_) async => http.Response(jsonEncode({'detail': 'bad code'}), 400),
      ),
    );
  });

  test('phone verify and recovery request use their exact payloads', () async {
    final requests = <http.Request>[];
    await http.runWithClient(
      () async {
        final phoneResult = await verifyRecoveryPhoneOtp(
          recoveryToken: 'email-token',
          phone: '+1234567890',
          idToken: 'firebase-token',
        );
        expect(phoneResult.ok, isTrue);
        expect(phoneResult.recoveryToken, 'updated-token');
        final requestResult = await submitRecoveryRequest(
          recoveryToken: 'updated-token',
          name: 'John Smith',
          email: 'user@example.com',
          phoneOnFile: '+1234567890',
          licenseNumber: 'LICENSE_NUMBER',
          note: 'I lost access to my old phone.',
        );
        expect(requestResult.ok, isTrue);
      },
      () => MockClient((r) async {
        requests.add(r);
        if (r.url.path.endsWith('/phone/verify')) {
          return http.Response(
            jsonEncode({'recovery_token': 'updated-token'}),
            200,
          );
        }
        return http.Response(jsonEncode({'success': true}), 200);
      }),
    );
    expect(jsonDecode(requests[0].body), {
      'recovery_token': 'email-token',
      'phone': '+1234567890',
      'id_token': 'firebase-token',
    });
    expect(jsonDecode(requests[1].body), {
      'recovery_token': 'updated-token',
      'name': 'John Smith',
      'email': 'user@example.com',
      'phone_on_file': '+1234567890',
      'license_number': 'LICENSE_NUMBER',
      'note': 'I lost access to my old phone.',
    });
  });
}
