import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/drive_report.dart';
import 'package:riden_driver_app/screens/drive_report/safety_score_donut.dart';

bool isRedAlarm(Color c) => c.r > 0.8 && c.g < 0.35 && c.b < 0.35;

void main() {
  group('donut maths', () {
    test('fraction of the ring', () {
      expect(donutFraction(null), 0);
      expect(donutFraction(0), 0);
      expect(donutFraction(50), 0.5);
      expect(donutFraction(87), closeTo(0.87, 1e-9));
      expect(donutFraction(100), 1);
      expect(donutFraction(150), 1);
      expect(donutFraction(-10), 0);
    });

    test('sweep angle', () {
      expect(donutSweep(0), 0);
      expect(donutSweep(0.25), closeTo(math.pi / 2, 1e-9));
      expect(donutSweep(0.5), closeTo(math.pi, 1e-9));
      expect(donutSweep(1), closeTo(2 * math.pi, 1e-9));
      expect(donutSweep(2), closeTo(2 * math.pi, 1e-9), reason: 'clamped');
      expect(donutSweep(-1), 0);
    });
  });

  group('tone', () {
    test('no score band is ever a red alarm', () {
      for (final score in [null, 0, 10, 40, 59, 60, 74, 75, 89, 90, 100]) {
        for (final c in donutGradient(score)) {
          expect(isRedAlarm(c), isFalse, reason: 'score=$score colour=$c');
        }
      }
    });

    test('each band has its own gradient of two colours', () {
      final seen = <String>{};
      for (final score in [95, 80, 65, 30]) {
        final g = donutGradient(score);
        expect(g, hasLength(2));
        seen.add(g.map((c) => c.toARGB32()).join(','));
      }
      expect(seen, hasLength(4));
      expect(donutGradient(null), hasLength(2));
    });

    test('the band boundaries match the wording', () {
      expect(donutGradient(90), donutGradient(100));
      expect(donutGradient(75), donutGradient(89));
      expect(donutGradient(60), donutGradient(74));
      expect(donutGradient(0), donutGradient(59));
      expect(safetyBandFor(90), SafetyBand.excellent);
    });
  });

  group('painter', () {
    test('repaints only when something changes', () {
      SafetyDonutPainter p({double f = 0.5, double w = 10, Color t = Colors.grey}) =>
          SafetyDonutPainter(fraction: f, colors: donutGradient(80), trackColor: t, strokeWidth: w);
      final base = p();
      expect(base.shouldRepaint(p()), isFalse);
      expect(base.shouldRepaint(p(f: 0.6)), isTrue);
      expect(base.shouldRepaint(p(w: 12)), isTrue);
      expect(base.shouldRepaint(p(t: Colors.white)), isTrue);
    });

    testWidgets('paints without errors for empty, partial, full and out-of-range rings', (tester) async {
      for (final f in [0.0, 0.0005, 0.37, 1.0, 1.5, -0.2]) {
        await tester.pumpWidget(
          MaterialApp(
            home: CustomPaint(
              size: const Size(200, 200),
              painter: SafetyDonutPainter(
                fraction: f,
                colors: donutGradient(87),
                trackColor: Colors.white24,
                strokeWidth: 16,
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: 'fraction=$f');
      }
    });
  });

  group('widget', () {
    Widget host(Widget child) => MaterialApp(home: Scaffold(body: Center(child: child)));

    testWidgets('shows the score', (tester) async {
      await tester.pumpWidget(host(const SafetyScoreDonut(score: 87, animate: false)));
      expect(find.byKey(const Key('safety-score-value')), findsOneWidget);
      expect(find.text('87'), findsOneWidget);
      expect(find.text('SAFETY SCORE'), findsOneWidget);
    });

    testWidgets('a trip with no score shows a dash, not zero', (tester) async {
      await tester.pumpWidget(host(const SafetyScoreDonut(score: null, animate: false)));
      expect(find.text('—'), findsOneWidget);
      expect(find.text('0'), findsNothing);
    });

    testWidgets('fills in over a second when animated', (tester) async {
      await tester.pumpWidget(host(const SafetyScoreDonut(score: 92)));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('92'), findsOneWidget);
    });
  });
}
