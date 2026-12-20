import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/support_typing_sender.dart';

// Short real durations (no fake_async in this package).
const _resend = Duration(milliseconds: 120);
const _idle = Duration(milliseconds: 80);

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  late List<bool> sent;
  late SupportTypingSender typing;

  setUp(() {
    sent = [];
    typing = SupportTypingSender((v) async => sent.add(v),
        resendEvery: _resend, idleAfter: _idle);
  });

  tearDown(() => typing.onSent());

  test('typing goes out once, then again only after the resend time', () async {
    typing.onDraftChanged('h');
    typing.onDraftChanged('he');
    expect(sent, [true]);
    for (var i = 0; i < 4; i++) {
      await _wait(40);
      typing.onDraftChanged('hel$i');
    }
    expect(sent, [true, true]);
  });

  test('a quiet draft sends one "stopped"', () async {
    typing.onDraftChanged('hello');
    await _wait(150);
    expect(sent, [true, false]);
    expect(typing.active, isFalse);
  });

  test('emptying the draft stops at once; sending resets silently', () async {
    typing.onDraftChanged('hi');
    typing.onDraftChanged(' ');
    expect(sent, [true, false]);
    typing.onDraftChanged('again');
    typing.onSent();
    await _wait(150);
    expect(sent, [true, false, true]);
  });

  test('dispose while typing says "stopped"; while idle says nothing', () {
    typing.dispose();
    expect(sent, isEmpty);
    typing.onDraftChanged('hi');
    typing.dispose();
    expect(sent, [true, false]);
  });
}
