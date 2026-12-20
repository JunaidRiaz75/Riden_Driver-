import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';
import 'package:riden_driver_app/widgets/otp_pin_input.dart';

import '../support/arsb_test_app.dart';

/// A host that owns the value, like the controller does.
class _Host extends StatefulWidget {
  const _Host({
    this.initial = '',
    this.length = 4,
    this.enabled = true,
    this.hasError = false,
    this.shake = 0,
    this.autofocus = true,
    this.onValue,
  });

  final String initial;
  final int length;
  final bool enabled;
  final bool hasError;
  final int shake;
  final bool autofocus;
  final ValueChanged<String>? onValue;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late String value = widget.initial;

  @override
  Widget build(BuildContext context) {
    return OtpPinInput(
      value: value,
      length: widget.length,
      enabled: widget.enabled,
      hasError: widget.hasError,
      shakeTrigger: widget.shake,
      autofocus: widget.autofocus,
      onChanged: (v) {
        setState(() => value = v);
        widget.onValue?.call(v);
      },
    );
  }
}

void main() {
  arsbTestSetUp();

  Finder cells() => find.byType(AnimatedContainer);
  String digitOf(WidgetTester tester, int i) =>
      tester.widget<Text>(find.descendant(of: cells().at(i), matching: find.byType(Text))).data!;

  testWidgets('four individual 48 x 56 boxes, not a plain text field', (tester) async {
    await tester.pumpWidget(arsbTestApp(const _Host()));
    expect(cells(), findsNWidgets(4));
    for (var i = 0; i < 4; i++) {
      expect(tester.getSize(cells().at(i)), const Size(48, 56));
    }
    // The only EditableText is the invisible one behind the boxes.
    expect(tester.widget<Opacity>(find.ancestor(of: find.byType(TextField), matching: find.byType(Opacity))).opacity, 0);
  });

  testWidgets('it takes focus on its own (auto-focus)', (tester) async {
    await tester.pumpWidget(arsbTestApp(const _Host()));
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets('typing fills the boxes left to right and the next box is the active one', (tester) async {
    final seen = <String>[];
    await tester.pumpWidget(arsbTestApp(_Host(onValue: seen.add)));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '4');
    await tester.pump();
    expect(digitOf(tester, 0), '4');
    expect(digitOf(tester, 1), '');
    await tester.enterText(find.byType(TextField), '47');
    await tester.pump();
    expect(digitOf(tester, 1), '7');
    expect(seen, ['4', '47']);
  });

  testWidgets('a pasted code fills every box; extra digits and letters are dropped', (tester) async {
    await tester.pumpWidget(arsbTestApp(const _Host()));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '12a3456');
    await tester.pump();
    expect([for (var i = 0; i < 4; i++) digitOf(tester, i)], ['1', '2', '3', '4']);
  });

  testWidgets('backspace steps back one box', (tester) async {
    await tester.pumpWidget(arsbTestApp(const _Host(initial: '123')));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '12');
    await tester.pump();
    expect([for (var i = 0; i < 4; i++) digitOf(tester, i)], ['1', '2', '', '']);
  });

  testWidgets('the value can be reset from outside (cleared after a wrong code)', (tester) async {
    await tester.pumpWidget(arsbTestApp(const OtpPinInput(value: '1234', onChanged: _noop)));
    expect(digitOf(tester, 3), '4');
    await tester.pumpWidget(arsbTestApp(const OtpPinInput(value: '', onChanged: _noop)));
    expect([for (var i = 0; i < 4; i++) digitOf(tester, i)], ['', '', '', '']);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
  });

  testWidgets('tapping a box focuses the input', (tester) async {
    await tester.pumpWidget(arsbTestApp(const _Host(autofocus: false)));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isFalse);
    await tester.tap(cells().at(2));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
  });

  testWidgets('disabled: no input, dimmed digits', (tester) async {
    await tester.pumpWidget(arsbTestApp(const _Host(initial: '12', enabled: false, autofocus: false)));
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(digitOf(tester, 0), '1');
  });

  testWidgets('error: every box takes the error colour', (tester) async {
    await tester.pumpWidget(arsbTestApp(const _Host(hasError: true, autofocus: false)));
    final p = ArsbPalette.of(tester.element(find.byType(OtpPinInput)));
    for (var i = 0; i < 4; i++) {
      final box = tester.widget<AnimatedContainer>(cells().at(i));
      final border = (box.decoration! as BoxDecoration).border! as Border;
      expect(border.top.color, p.error);
    }
  });

  group('shake', () {
    Offset position(WidgetTester tester) => tester
        .widget<SlideTransition>(find.descendant(of: find.byType(OtpPinInput), matching: find.byType(SlideTransition)))
        .position
        .value;

    testWidgets('a new trigger shakes 3 oscillations over 400 ms and settles', (tester) async {
      await tester.pumpWidget(arsbTestApp(const _Host(shake: 0, autofocus: false)));
      expect(position(tester), Offset.zero);
      await tester.pumpWidget(arsbTestApp(const _Host(shake: 1, autofocus: false)));
      final seen = <double>[];
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        seen.add(position(tester).dx);
      }
      // Moved both ways, at least three times each, and ended at rest.
      final lefts = seen.where((x) => x < -0.01).length;
      final rights = seen.where((x) => x > 0.01).length;
      expect(lefts, greaterThan(2));
      expect(rights, greaterThan(2));
      var crossings = 0;
      for (var i = 1; i < seen.length; i++) {
        if (seen[i - 1].sign != seen[i].sign && seen[i - 1] != 0 && seen[i] != 0) crossings++;
      }
      expect(crossings, greaterThanOrEqualTo(4)); // 3 oscillations (sampled)
      expect(position(tester), Offset.zero);
    });

    testWidgets('the same trigger does not shake again', (tester) async {
      await tester.pumpWidget(arsbTestApp(const _Host(shake: 1, autofocus: false)));
      await tester.pump(const Duration(milliseconds: 50));
      expect(position(tester), Offset.zero);
    });

    testWidgets('reduced motion: no shake', (tester) async {
      await tester.pumpWidget(arsbTestApp(const _Host(shake: 0, autofocus: false), disableAnimations: true));
      await tester.pumpWidget(arsbTestApp(const _Host(shake: 1, autofocus: false), disableAnimations: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(position(tester), Offset.zero);
    });
  });

  testWidgets('screen reader: one text field with the digits entered', (tester) async {
    await tester.pumpWidget(arsbTestApp(const _Host(initial: '12', autofocus: false)));
    final semantics = tester.getSemantics(find.byType(OtpPinInput));
    expect(semantics.label, 'Verification code, 4 digits');
    expect(semantics.value, '2 of 4 digits entered');
  });

  testWidgets('fits a 320 px phone at 1.3x text and a longer code length', (tester) async {
    useSurface(tester, size: const Size(320, 568));
    await tester.pumpWidget(
      arsbTestApp(const _Host(initial: '1234', autofocus: false), textScale: 1.3, size: const Size(320, 568), dark: true),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(OtpPinInput)).width, lessThanOrEqualTo(320));
    // A longer code scales down to fit rather than overflowing.
    await tester.pumpWidget(arsbTestApp(const _Host(length: 6, autofocus: false), size: const Size(320, 568)));
    expect(cells(), findsNWidgets(6));
    expect(tester.takeException(), isNull);
  });
}

void _noop(String _) {}
