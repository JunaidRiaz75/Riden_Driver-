import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/matching_hint.dart';

void main() {
  group('MatchingHint.tryParse', () {
    test('the full shape', () {
      final h = MatchingHint.tryParse({
        'id': 'h1',
        'message': 'Busy near Kitsilano',
        'zone_label': 'Kitsilano',
        'severity': 'warning',
      })!;
      expect(h.id, 'h1');
      expect(h.message, 'Busy near Kitsilano');
      expect(h.zoneLabel, 'Kitsilano');
      expect(h.severity, MatchingHintSeverity.warning);
      expect(h.isWarning, isTrue);
    });

    test('message only: info, no zone, a stable id made from the text', () {
      final a = MatchingHint.tryParse({'message': 'Stay near downtown'})!;
      final b = MatchingHint.tryParse({'message': 'Stay near downtown'})!;
      expect(a.severity, MatchingHintSeverity.info);
      expect(a.zoneLabel, isNull);
      expect(a.id, isNotEmpty);
      expect(a.id, b.id);
    });

    test('severity aliases: level / type / kind, "warn"', () {
      for (final key in ['level', 'type', 'kind']) {
        expect(MatchingHint.tryParse({'message': 'm', key: 'warning'})!.isWarning, isTrue, reason: key);
      }
      expect(MatchingHint.tryParse({'message': 'm', 'severity': 'WARN'})!.isWarning, isTrue);
      expect(MatchingHint.tryParse({'message': 'm', 'severity': 'info'})!.isWarning, isFalse);
      expect(MatchingHint.tryParse({'message': 'm', 'severity': 'banana'})!.isWarning, isFalse);
    });

    test('zone alias and blank zones', () {
      expect(MatchingHint.tryParse({'message': 'm', 'zone': 'Gastown'})!.zoneLabel, 'Gastown');
      expect(MatchingHint.tryParse({'message': 'm', 'zone_label': '  '})!.zoneLabel, isNull);
      expect(MatchingHint.tryParse({'message': 'm', 'zone_label': null})!.zoneLabel, isNull);
      expect(MatchingHint.tryParse({'message': 'm', 'zone_label': 'null'})!.zoneLabel, isNull);
    });

    for (final body in <Object?>[null, 'x', 3, [], {}, {'message': ''}, {'message': '   '}, {'message': null}, {'zone_label': 'z'}]) {
      test('no hint from $body', () => expect(MatchingHint.tryParse(body), isNull));
    }
  });

  group('MatchingHint.parseResponse', () {
    test('{"hints": [...]}', () {
      final out = MatchingHint.parseResponse({
        'hints': [
          {'id': 'a', 'message': 'one'},
          {'id': 'b', 'message': 'two', 'severity': 'warning'},
        ],
      });
      expect(out.map((h) => h.id), ['a', 'b']);
    });

    test('a bare list', () {
      expect(MatchingHint.parseResponse([{'message': 'one'}]).single.message, 'one');
    });

    test('unreadable rows are skipped, the rest are kept, duplicates dropped', () {
      final out = MatchingHint.parseResponse({
        'hints': [
          {'id': 'a', 'message': 'one'},
          'garbage',
          {'id': 'b'},
          {'id': 'a', 'message': 'one again'},
          {'id': 'c', 'message': 'three'},
        ],
      });
      expect(out.map((h) => h.id), ['a', 'c']);
    });

    for (final body in <Object?>[null, 'x', 5, {}, {'hints': 'nope'}, {'hints': null}]) {
      test('wrong shape is empty: $body', () => expect(MatchingHint.parseResponse(body), isEmpty));
    }
  });

  test('value semantics', () {
    const a = MatchingHint(id: '1', message: 'm');
    expect(a, const MatchingHint(id: '1', message: 'm'));
    expect(a, isNot(const MatchingHint(id: '2', message: 'm')));
  });
}
