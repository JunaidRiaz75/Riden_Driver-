import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/widgets/arsb/arsb.dart';

import '../support/arsb_test_app.dart';

void main() {
  arsbTestSetUp();

  group('ArsbEntrance', () {
    testWidgets('fades in and slides 12 dp up over 250 ms', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(const ArsbEntrance(child: Text('hello'))),
      );
      FadeTransition fade() =>
          tester.widget(find.ancestor(of: find.text('hello'), matching: find.byType(FadeTransition)).first);
      expect(fade().opacity.value, 0);
      final startY = tester.getTopLeft(find.text('hello')).dy;
      await tester.pump(const Duration(milliseconds: 125));
      expect(fade().opacity.value, inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 130));
      expect(fade().opacity.value, 1);
      final endY = tester.getTopLeft(find.text('hello')).dy;
      expect(startY - endY, closeTo(12, 0.01));
    });

    testWidgets('reduced motion: shown at once, no travel', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          const ArsbEntrance(child: Text('hello')),
          disableAnimations: true,
        ),
      );
      final y0 = tester.getTopLeft(find.text('hello')).dy;
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getTopLeft(find.text('hello')).dy, y0);
      expect(
        tester.widget<FadeTransition>(find.ancestor(of: find.text('hello'), matching: find.byType(FadeTransition)).first).opacity.value,
        1,
      );
    });

    testWidgets('delay staggers without leaving a timer pending', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          const ArsbEntrance(
            delay: Duration(milliseconds: 100),
            child: Text('late'),
          ),
        ),
      );
      FadeTransition fade() =>
          tester.widget(find.ancestor(of: find.text('late'), matching: find.byType(FadeTransition)).first);
      await tester.pump(const Duration(milliseconds: 90));
      expect(fade().opacity.value, 0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(fade().opacity.value, 1);
    });

    testWidgets('banner variant starts 48 dp above and pop scales from 0.8', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(const ArsbEntrance.banner(child: Text('b'))),
      );
      final y0 = tester.getTopLeft(find.text('b')).dy;
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getTopLeft(find.text('b')).dy - y0, closeTo(48, 0.01));

      await tester.pumpWidget(
        arsbTestApp(const ArsbEntrance.pop(key: Key('fresh'), child: SizedBox(width: 100, height: 20, key: Key('pop')))),
      );
      double scale() => tester
          .widgetList<Transform>(
            find.ancestor(of: find.byKey(const Key('pop')), matching: find.byType(Transform)),
          )
          .map((t) => t.transform.storage[0])
          .reduce((a, b) => a < b ? a : b);
      expect(scale(), closeTo(0.8, 0.01));
      await tester.pump(const Duration(milliseconds: 160));
      expect(scale(), closeTo(1.0, 0.01));
    });
  });

  group('CountdownRing', () {
    testWidgets('shows the seconds and a screen-reader label', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(const CountdownRing(secondsRemaining: 42, totalSeconds: 90)),
      );
      expect(find.text('42'), findsOneWidget);
      expect(find.bySemanticsLabel('42 seconds remaining'), findsOneWidget);
    });

    testWidgets('singular label and clamping', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(const CountdownRing(secondsRemaining: 1, totalSeconds: 30)),
      );
      expect(find.bySemanticsLabel('1 second remaining'), findsOneWidget);
      await tester.pumpWidget(
        arsbTestApp(const CountdownRing(secondsRemaining: -5, totalSeconds: 30)),
      );
      expect(find.text('0'), findsOneWidget);
      await tester.pumpWidget(
        arsbTestApp(const CountdownRing(secondsRemaining: 99, totalSeconds: 30)),
      );
      expect(find.text('30'), findsOneWidget);
    });

    testWidgets('keeps its size at 1.3x text and in dark mode', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          const CountdownRing(secondsRemaining: 88, totalSeconds: 90),
          dark: true,
          textScale: 1.3,
        ),
      );
      expect(tester.getSize(find.byType(CountdownRing)), const Size(32, 32));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a custom semantics label wins', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          const CountdownRing(
            secondsRemaining: 5,
            totalSeconds: 30,
            semanticsLabel: 'Offer expires soon',
          ),
        ),
      );
      expect(find.bySemanticsLabel('Offer expires soon'), findsOneWidget);
    });
  });

  group('SuccessTick', () {
    testWidgets('runs, then reports completion', (tester) async {
      var done = 0;
      await tester.pumpWidget(
        arsbTestApp(
          SuccessTick(
            duration: const Duration(milliseconds: 400),
            onCompleted: () => done++,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(done, 0);
      await tester.pump(const Duration(milliseconds: 250));
      expect(done, 1);
    });

    testWidgets('reduced motion shows the finished tick and still completes', (tester) async {
      var done = 0;
      await tester.pumpWidget(
        arsbTestApp(
          SuccessTick(onCompleted: () => done++, semanticsLabel: 'Verified'),
          disableAnimations: true,
        ),
      );
      await tester.pump();
      expect(done, 1);
      expect(find.bySemanticsLabel('Verified'), findsOneWidget);
    });

    testWidgets('holdAtEnd keeps it fully opaque', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(const SuccessTick(holdAtEnd: true)),
      );
      await tester.pump(const Duration(milliseconds: 1300));
      final opacity = tester.widget<Opacity>(find.descendant(of: find.byType(SuccessTick), matching: find.byType(Opacity)));
      expect(opacity.opacity, 1);
    });
  });

  group('AccentBanner', () {
    testWidgets('has a 4 px accent edge, a 56 dp minimum and is tappable', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        arsbTestApp(
          Padding(
            padding: const EdgeInsets.all(16),
            child: AccentBanner(
              accent: Colors.orange,
              icon: Icons.warning_amber_rounded,
              animate: false,
              onTap: () => taps++,
              semanticsLabel: 'Heads up',
              child: const Text('Body'),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(AccentBanner)).height, greaterThanOrEqualTo(56));
      final edge = find.byWidgetPredicate(
        (w) => w is Container && w.color == Colors.orange,
      );
      expect(tester.getSize(edge).width, 4);
      await tester.tap(find.text('Body'));
      expect(taps, 1);
      expect(find.bySemanticsLabel('Heads up'), findsOneWidget);
    });

    testWidgets('trailing control is separate from the body tap', (tester) async {
      var body = 0, close = 0;
      await tester.pumpWidget(
        arsbTestApp(
          AccentBanner(
            accent: Colors.red,
            icon: Icons.error_rounded,
            animate: false,
            onTap: () => body++,
            trailing: IconButton(
              onPressed: () => close++,
              icon: const Icon(Icons.close_rounded),
            ),
            child: const Text('Body'),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(close, 1);
      expect(body, 0);
    });

    testWidgets('slides down on first build', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          const AccentBanner(
            accent: Colors.red,
            icon: Icons.error_rounded,
            child: Text('Body'),
          ),
        ),
      );
      final y0 = tester.getTopLeft(find.text('Body')).dy;
      await tester.pump(const Duration(milliseconds: 320));
      expect(tester.getTopLeft(find.text('Body')).dy - y0, closeTo(48, 0.01));
    });
  });

  group('showArsbSheet', () {
    Future<void> open(
      WidgetTester tester, {
      bool dismissible = true,
      Color? accent,
    }) async {
      await tester.pumpWidget(
        arsbTestApp(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showArsbSheet<void>(
                context: context,
                dismissible: dismissible,
                accent: accent,
                builder: (_) => const Text('sheet body'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('draws a 4x32 drag handle and its content', (tester) async {
      await open(tester);
      expect(find.text('sheet body'), findsOneWidget);
      expect(find.bySemanticsLabel('Drag handle'), findsOneWidget);
      final handle = find.descendant(
        of: find.bySemanticsLabel('Drag handle'),
        matching: find.byType(Container),
      );
      expect(tester.getSize(handle.first), const Size(32, 4));
    });

    testWidgets('dismissible closes on a barrier tap', (tester) async {
      await open(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('sheet body'), findsNothing);
    });

    testWidgets('non-dismissible ignores barrier, drag and back', (tester) async {
      await open(tester, dismissible: false, accent: Colors.orange);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('sheet body'), findsOneWidget);

      await tester.drag(find.text('sheet body'), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(find.text('sheet body'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('sheet body'), findsOneWidget);
    });

    testWidgets('very large text scrolls instead of overflowing', (tester) async {
      useSurface(tester, size: const Size(320, 480));
      await tester.pumpWidget(
        arsbTestApp(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showArsbSheet<void>(
                context: context,
                builder: (_) => Column(
                  children: [for (var i = 0; i < 40; i++) Text('line $i')],
                ),
              ),
              child: const Text('open'),
            ),
          ),
          textScale: 1.3,
          size: const Size(320, 480),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('PressWeight', () {
    testWidgets('scales to 98 % and deepens while pressed', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          const PressWeight(
            child: SizedBox(width: 100, height: 100, key: Key('p'), child: ColoredBox(color: Colors.blue)),
          ),
        ),
      );
      final gesture = await tester.startGesture(tester.getCenter(find.byKey(const Key('p'))));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 0.98);
      final veil = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      expect((veil.decoration! as BoxDecoration).color!.a, greaterThan(0));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
    });

    testWidgets('does nothing when disabled', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          const PressWeight(
            enabled: false,
            child: SizedBox(width: 100, height: 100, key: Key('p'), child: ColoredBox(color: Colors.blue)),
          ),
        ),
      );
      final g = await tester.startGesture(tester.getCenter(find.byKey(const Key('p'))));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
      await g.up();
    });
  });

  group('ArsbButton', () {
    testWidgets('fires on tap, is at least 48 dp tall, exposes a label', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        arsbTestApp(ArsbButton(label: 'Go', onPressed: () => taps++)),
      );
      expect(tester.getSize(find.byType(ArsbButton)).height, greaterThanOrEqualTo(48));
      await tester.tap(find.text('Go'));
      expect(taps, 1);
      expect(find.bySemanticsLabel('Go'), findsOneWidget);
    });

    testWidgets('disabled and loading do not fire; loading keeps the width', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        arsbTestApp(
          SizedBox(width: 300, child: ArsbButton(label: 'Save', onPressed: () => taps++)),
        ),
      );
      final width = tester.getSize(find.byType(ArsbButton)).width;
      await tester.pumpWidget(
        arsbTestApp(
          SizedBox(
            width: 300,
            child: ArsbButton(label: 'Save', loading: true, onPressed: () => taps++),
          ),
        ),
      );
      expect(tester.getSize(find.byType(ArsbButton)).width, width);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(ArsbButton), warnIfMissed: false);
      expect(taps, 0);

      await tester.pumpWidget(
        arsbTestApp(const ArsbButton(label: 'Save', onPressed: null)),
      );
      await tester.tap(find.byType(ArsbButton), warnIfMissed: false);
      expect(taps, 0);
    });

    testWidgets('every tone renders in light and dark at 1.3x text, 320 px', (tester) async {
      for (final dark in [false, true]) {
        for (final tone in ArsbTone.values) {
          await tester.pumpWidget(
            arsbTestApp(
              SizedBox(
                width: 288,
                child: ArsbButton(
                  label: 'Yes, I\'m good',
                  tone: tone,
                  icon: Icons.check_rounded,
                  highStakes: true,
                  onPressed: () {},
                ),
              ),
              dark: dark,
              textScale: 1.3,
              size: const Size(320, 640),
            ),
          );
          expect(tester.takeException(), isNull, reason: '$tone dark=$dark');
        }
      }
    });
  });

  group('ArsbButton contrast', () {
    for (final dark in [false, true]) {
      for (final tone in ArsbTone.values) {
        testWidgets('$tone label is readable on its fill, whole width (dark=$dark)', (tester) async {
          late ArsbPalette p;
          await tester.pumpWidget(
            arsbTestApp(
              Builder(
                builder: (context) {
                  p = ArsbPalette.of(context);
                  return const SizedBox();
                },
              ),
              dark: dark,
            ),
          );
          await tester.pump(const Duration(seconds: 1));
          final g = ArsbButton.gradientFor(tone, p);
          final fg = ArsbButton.foregroundFor(tone, p);
          for (final t in [0.0, 0.25, 0.5, 0.75, 1.0]) {
            final fill = Color.lerp(g[0], g[1], t)!;
            // the centre of the button carries the label: it must clear AA
            // (4.5); the ends only need the large-text 3.0
            expect(
              ArsbPalette.contrast(Color.alphaBlend(fg, fill), fill),
              greaterThanOrEqualTo((t - 0.5).abs() <= 0.25 ? 4.5 : 3.0),
              reason: '$tone t=$t dark=$dark',
            );
          }
        });
      }
    }
  });

  group('ArsbShimmer', () {
    testWidgets('draws skeleton boxes and announces loading', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          const ArsbShimmer(
            child: ArsbSkeletonBox(width: 120, height: 16, radius: 8),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ArsbSkeletonBox), findsOneWidget);
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    });

    testWidgets('reduced motion renders a still skeleton', (tester) async {
      await tester.pumpWidget(
        arsbTestApp(
          const ArsbShimmer(child: ArsbSkeletonBox(width: 120)),
          disableAnimations: true,
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    });
  });

  group('haptics', () {
    testWidgets('are safe to call without a platform', (tester) async {
      ArsbHaptics.enabled = true;
      ArsbHaptics.selection();
      ArsbHaptics.confirm();
      ArsbHaptics.heavy();
      ArsbHaptics.enabled = false;
    });
  });
}
