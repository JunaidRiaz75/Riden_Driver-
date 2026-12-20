import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/liveness_result.dart';

void main() {
  test('pass / fail / retry with a reason', () {
    final pass = LivenessResult.tryParse({'liveness': 'pass'})!;
    expect(pass.verdict, LivenessVerdict.pass);
    expect(pass.reason, isNull);

    final retry = LivenessResult.tryParse({
      'liveness': 'retry',
      'liveness_reason': 'Too much background noise - find a quieter spot',
    })!;
    expect(retry.verdict, LivenessVerdict.retry);
    expect(retry.reason, 'Too much background noise - find a quieter spot');

    expect(LivenessResult.tryParse({'liveness': 'fail', 'liveness_reason': 'x'})!.verdict, LivenessVerdict.fail);
  });

  test('the verdict is case-insensitive and trimmed', () {
    expect(LivenessResult.tryParse({'liveness': ' PASS '})!.verdict, LivenessVerdict.pass);
  });

  test('liveness_reason is read when present and is null when null or absent', () {
    final withReason = LivenessResult.tryParse({
      'liveness': 'retry',
      'liveness_reason': '  Too quiet - speak a little louder  ',
    })!;
    expect(withReason.reason, 'Too quiet - speak a little louder');

    // A pass and a hard fail carry liveness_reason: null.
    expect(LivenessResult.tryParse({'liveness': 'pass', 'liveness_reason': null})!.reason, isNull);
    expect(LivenessResult.tryParse({'liveness': 'fail', 'liveness_reason': null})!.reason, isNull);
    expect(LivenessResult.tryParse({'liveness': 'retry'})!.reason, isNull);
  });

  test('the old "reason" key is no longer read', () {
    expect(LivenessResult.tryParse({'liveness': 'retry', 'reason': 'old key'})!.reason, isNull);
  });

  test('a blank or "null" liveness_reason is no reason', () {
    expect(LivenessResult.tryParse({'liveness': 'retry', 'liveness_reason': ''})!.reason, isNull);
    expect(LivenessResult.tryParse({'liveness': 'retry', 'liveness_reason': '   '})!.reason, isNull);
    expect(LivenessResult.tryParse({'liveness': 'retry', 'liveness_reason': 'null'})!.reason, isNull);
  });

  test('extra fields are ignored', () {
    final r = LivenessResult.tryParse({
      'liveness': 'pass',
      'score': 0.93,
      'challenge_word': 'maple',
    })!;
    expect(r.verdict, LivenessVerdict.pass);
  });

  for (final body in <Object?>[null, 'pass', 3, [], {}, {'liveness': 'maybe'}, {'liveness': null}, {'liveness_reason': 'x'}]) {
    test('unreadable: $body', () => expect(LivenessResult.tryParse(body), isNull));
  }

  test('value semantics', () {
    expect(const LivenessResult(LivenessVerdict.retry, reason: 'a'), const LivenessResult(LivenessVerdict.retry, reason: 'a'));
    expect(const LivenessResult(LivenessVerdict.retry), isNot(const LivenessResult(LivenessVerdict.fail)));
  });
}
