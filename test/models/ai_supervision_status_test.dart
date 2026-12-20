import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/ai_supervision_status.dart';

void main() {
  AiSupervisionState? parse(Object? body) =>
      AiSupervisionStatus.tryParse(body)?.state;

  group('the admin /ops/ai-status shape (still tolerated)', () {
    test('effective true = active', () {
      expect(parse({'enabled': true, 'effective': true}), AiSupervisionState.active);
    });

    test('effective false = manual, even while the request is still "on"', () {
      expect(parse({'enabled': true, 'effective': false}), AiSupervisionState.manual);
    });

    test('effective wins during a pending switch-off', () {
      // enabled=false is requested but the grace period has not run out: the
      // ARSB is still doing its job, so the driver is told it is active.
      expect(
        parse({
          'enabled': false,
          'effective': true,
          'pending_off_at': '2026-10-04T12:00:00Z',
          'grace_seconds': 30,
          'server_time': '2026-10-04T11:59:40Z',
        }),
        AiSupervisionState.active,
      );
    });

    test('extra admin fields are ignored', () {
      expect(
        parse({
          'effective': true,
          'last_changed_by': 'a1b2',
          'last_reason': 'testing',
          'reasons': ['maintenance'],
          'can_toggle': false,
        }),
        AiSupervisionState.active,
      );
    });
  });

  group("the brief's shape", () {
    test('ai_enabled true / false', () {
      expect(parse({'ai_enabled': true}), AiSupervisionState.active);
      expect(parse({'ai_enabled': false}), AiSupervisionState.manual);
    });

    test('ai_enabled beats enabled', () {
      expect(parse({'ai_enabled': false, 'enabled': true}), AiSupervisionState.manual);
    });

    test('enabled alone is enough', () {
      expect(parse({'enabled': false}), AiSupervisionState.manual);
    });

    test('"true" / "false" strings are accepted', () {
      expect(parse({'ai_enabled': 'true'}), AiSupervisionState.active);
      expect(parse({'ai_enabled': ' False '}), AiSupervisionState.manual);
    });
  });

  group('unreadable bodies are null (unknown)', () {
    for (final body in <Object?>[
      null,
      <String, Object?>{},
      [],
      'ok',
      42,
      {'ai_enabled': null},
      {'ai_enabled': 'maybe'},
      {'ai_enabled': 1},
      {'detail': 'Not authorised'},
    ]) {
      test('$body', () => expect(AiSupervisionStatus.tryParse(body), isNull));
    }
  });

  test('value semantics', () {
    expect(
      const AiSupervisionStatus(AiSupervisionState.active),
      const AiSupervisionStatus(AiSupervisionState.active),
    );
    expect(const AiSupervisionStatus(AiSupervisionState.active).isKnown, isTrue);
    expect(const AiSupervisionStatus(AiSupervisionState.unknown).isKnown, isFalse);
  });
}
