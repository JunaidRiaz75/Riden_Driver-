// The driver app opens its ARSB telemetry socket only while the server's
// GET /config/client-flags says `arsb_telemetry_enabled` (API FINDINGS #16:
// it streamed 1 Hz GPS on every accept while the API -> ARSB wiring was
// off). Only an explicit false turns it off: a server without the key keeps
// today's behaviour.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/arsb_telemetry_policy.dart';

void main() {
  final policy = ArsbTelemetryPolicy.I;
  tearDown(policy.resetForTests);

  test('enabledFrom: only the JSON literal false turns it off', () {
    expect(ArsbTelemetryPolicy.enabledFrom({'arsb_telemetry_enabled': false}), isFalse);
    for (final body in <Object?>[
      {'arsb_telemetry_enabled': true},
      {'behavioral_analytics_enabled': false}, // a server from before the flag
      {'arsb_telemetry_enabled': 'false'},
      {'arsb_telemetry_enabled': 0},
      null,
      'oops',
    ]) {
      expect(ArsbTelemetryPolicy.enabledFrom(body), isTrue, reason: '$body');
    }
  });

  test('server says false: off, cached for the TTL', () async {
    var calls = 0;
    ArsbTelemetryPolicy.fetcher = () async {
      calls++;
      return {'arsb_telemetry_enabled': false};
    };
    expect(await policy.enabled(), isFalse);
    expect(await policy.enabled(), isFalse);
    expect(calls, 1);
  });

  test('unreachable: the last answer, else on', () async {
    ArsbTelemetryPolicy.fetcher = () async => throw StateError('503');
    expect(await policy.enabled(), isTrue);

    var now = DateTime(2026, 10, 10, 12);
    ArsbTelemetryPolicy.clock = () => now;
    ArsbTelemetryPolicy.fetcher = () async => {'arsb_telemetry_enabled': false};
    expect(await policy.enabled(), isFalse);
    now = now.add(const Duration(minutes: 6)); // past the TTL
    ArsbTelemetryPolicy.fetcher = () async => throw StateError('timeout');
    expect(await policy.enabled(), isFalse, reason: 'the server last said off');
  });
}
