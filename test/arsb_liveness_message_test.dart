// The M-02 LIVENESS frame: {"type":"LIVENESS","liveness":"pass"|"retry"|"fail",
// "liveness_reason": string|null}. Parsed by ArsbMessage like every other frame.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/models/liveness_result.dart';

String frame(Map<String, dynamic> m) => jsonEncode(m);

ArsbLiveness? liveness(Object? raw) {
  final m = ArsbMessage.tryParse(raw);
  return m is ArsbLiveness ? m : null;
}

void main() {
  group('LIVENESS frame', () {
    test('pass: verdict pass, liveness_reason null', () {
      final m = liveness(frame({'type': 'LIVENESS', 'liveness': 'pass', 'liveness_reason': null}))!;
      expect(m.result.verdict, LivenessVerdict.pass);
      expect(m.result.reason, isNull);
    });

    test('retry: liveness_reason is read when present', () {
      final m = liveness(frame({
        'type': 'LIVENESS',
        'liveness': 'retry',
        'liveness_reason': 'Too much background noise - find a quieter spot',
      }))!;
      expect(m.result.verdict, LivenessVerdict.retry);
      expect(m.result.reason, 'Too much background noise - find a quieter spot');
    });

    test('retry without a liveness_reason key: no reason', () {
      final m = liveness(frame({'type': 'LIVENESS', 'liveness': 'retry'}))!;
      expect(m.result.verdict, LivenessVerdict.retry);
      expect(m.result.reason, isNull);
    });

    test('fail: verdict fail, liveness_reason null', () {
      final m = liveness(frame({'type': 'LIVENESS', 'liveness': 'fail', 'liveness_reason': null}))!;
      expect(m.result.verdict, LivenessVerdict.fail);
      expect(m.result.reason, isNull);
    });

    test('the old "reason" key is not read', () {
      final m = liveness(frame({'type': 'LIVENESS', 'liveness': 'retry', 'reason': 'old'}))!;
      expect(m.result.reason, isNull);
    });

    test('the type and the verdict are case-insensitive', () {
      expect(liveness(frame({'type': 'liveness', 'liveness': ' RETRY '}))!.result.verdict, LivenessVerdict.retry);
    });

    test('an already-decoded map is accepted', () {
      expect(liveness({'type': 'LIVENESS', 'liveness': 'pass'})!.result.verdict, LivenessVerdict.pass);
    });

    for (final body in <Map<String, dynamic>>[
      {'type': 'LIVENESS'},
      {'type': 'LIVENESS', 'liveness': null},
      {'type': 'LIVENESS', 'liveness': 'maybe'},
      {'type': 'LIVENESS', 'liveness': ''},
      {'type': 'LIVENESS', 'liveness_reason': 'x'},
    ]) {
      test('an unreadable verdict is dropped (null), never a half-parsed message: $body', () {
        expect(ArsbMessage.tryParse(frame(body)), isNull);
      });
    }

    test('extra fields are ignored', () {
      final m = liveness(frame({'type': 'LIVENESS', 'liveness': 'pass', 'score': 0.9, 'attempt': 1}))!;
      expect(m.result.verdict, LivenessVerdict.pass);
    });

    test('it is no longer an unknown message type', () {
      expect(ArsbMessage.tryParse(frame({'type': 'LIVENESS', 'liveness': 'pass'})), isNot(isA<ArsbUnknownMessage>()));
    });
  });
}
