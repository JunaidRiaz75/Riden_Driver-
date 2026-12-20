// Go Online blocks on an unverified email only while the server says so:
// GET /config/client-flags -> driver_email_required_to_go_online. The
// server's go-online has no email check (API 38c1f909), so false, a missing
// key (an older API) and an unreachable server all let the driver through.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/go_online_email_policy.dart';

void main() {
  final policy = GoOnlineEmailPolicy.I;
  tearDown(policy.resetForTests);

  group('requiredFrom', () {
    test('only the JSON literal true requires an email', () {
      expect(GoOnlineEmailPolicy.requiredFrom({'driver_email_required_to_go_online': true}), isTrue);
      for (final body in <Object?>[
        {'driver_email_required_to_go_online': false},
        {'behavioral_analytics_enabled': false}, // today's production API
        {'driver_email_required_to_go_online': 'true'},
        {'driver_email_required_to_go_online': 1},
        null,
        'oops',
        [],
      ]) {
        expect(GoOnlineEmailPolicy.requiredFrom(body), isFalse, reason: '$body');
      }
    });
  });

  group('emailRequired', () {
    test('server says false: not required', () async {
      GoOnlineEmailPolicy.fetcher = () async => {'driver_email_required_to_go_online': false};
      expect(await policy.emailRequired(), isFalse);
    });

    test('server says true: required', () async {
      GoOnlineEmailPolicy.fetcher = () async => {'driver_email_required_to_go_online': true};
      expect(await policy.emailRequired(), isTrue);
    });

    test('an older server without the key: not required', () async {
      GoOnlineEmailPolicy.fetcher = () async => {'behavioral_analytics_enabled': false};
      expect(await policy.emailRequired(), isFalse);
    });

    test('unreachable: not required, and the next tap asks again', () async {
      var calls = 0;
      GoOnlineEmailPolicy.fetcher = () async {
        calls++;
        throw StateError('client-flags answered 503');
      };
      expect(await policy.emailRequired(), isFalse);
      expect(await policy.emailRequired(), isFalse);
      expect(calls, 2);
    });

    test('an answer is cached for the TTL, then re-read', () async {
      var now = DateTime(2026, 10, 9, 12);
      GoOnlineEmailPolicy.clock = () => now;
      var calls = 0;
      var value = true;
      GoOnlineEmailPolicy.fetcher = () async {
        calls++;
        return {'driver_email_required_to_go_online': value};
      };
      expect(await policy.emailRequired(), isTrue);
      value = false;
      now = now.add(const Duration(minutes: 4));
      expect(await policy.emailRequired(), isTrue);
      expect(calls, 1);
      now = now.add(const Duration(minutes: 2));
      expect(await policy.emailRequired(), isFalse);
      expect(calls, 2);
    });

    test('concurrent callers share one request', () async {
      var calls = 0;
      GoOnlineEmailPolicy.fetcher = () async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return {'driver_email_required_to_go_online': true};
      };
      final both = await Future.wait([policy.emailRequired(), policy.emailRequired()]);
      expect(both, [true, true]);
      expect(calls, 1);
    });
  });
}
