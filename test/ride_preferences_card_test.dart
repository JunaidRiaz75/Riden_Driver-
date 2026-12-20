// The accepted-ride card for the passenger's preferences: small chips for the
// comfort choices, a separate high-contrast "Accessibility needs" block, and
// nothing at all when there is nothing to say.


import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/Ride/ride_detail_cards.dart';
import 'package:riden_driver_app/models/passenger_ride_prefs.dart';

PassengerRidePrefs _prefs({Map<String, dynamic>? comfort, List<dynamic>? needs}) => PassengerRidePrefs.fromRideJson({
      'passenger_preferences': ?comfort,
      'accessibility_needs': ?needs,
    });

Future<void> _pump(WidgetTester tester, Widget child, {Brightness brightness = Brightness.dark}) async {
  final onError = FlutterError.onError;
  FlutterError.onError = (d) {
    if (d.exceptionAsString().contains('overflowed')) return; // Ahem is wider than Poppins
    onError?.call(d);
  };
  addTearDown(() => FlutterError.onError = onError);
  tester.view.physicalSize = const Size(1170, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ScreenUtilInit(
    designSize: const Size(390, 844),
    builder: (_, _) => MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(body: SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(16), child: child))),
    ),
  ));
  await tester.pump();
}

/// WCAG contrast ratio of two opaque colours.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  const wheelchair = {'key': 'wheelchair', 'label': 'Wheelchair - needs space to load it'};
  const extraTime = {'key': 'extra_time', 'label': 'Needs extra time to get in and out'};

  group('comfort chips', () {
    testWidgets('shows a chip per choice made, under a small heading', (tester) async {
      await _pump(
        tester,
        RidePreferencesCard(prefs: _prefs(comfort: {'temperature': 'cool', 'conversation': 'quiet', 'music': 'off'})),
      );
      expect(find.byKey(RidePreferencesCard.comfortKey), findsOneWidget);
      expect(find.text('RIDER PREFERENCES'), findsOneWidget);
      expect(find.text('Prefers cool'), findsOneWidget);
      expect(find.text('Prefers quiet'), findsOneWidget);
      expect(find.text('Music off'), findsOneWidget);
      expect(find.byIcon(Icons.ac_unit_rounded), findsOneWidget);
      expect(find.byIcon(Icons.volume_mute_rounded), findsOneWidget);
      expect(find.byIcon(Icons.music_off_rounded), findsOneWidget);
      // and no accessibility block when there are no needs
      expect(find.byKey(RidePreferencesCard.accessibilityKey), findsNothing);
      expect(find.text('Accessibility needs'), findsNothing);
    });

    testWidgets('"no preference" choices get no chip', (tester) async {
      await _pump(
        tester,
        RidePreferencesCard(
          prefs: _prefs(comfort: {'temperature': 'no_preference', 'conversation': 'chatty', 'music': 'no_preference'}),
        ),
      );
      expect(find.text('Enjoys a chat'), findsOneWidget);
      expect(find.byIcon(Icons.ac_unit_rounded), findsNothing);
      expect(find.byIcon(Icons.wb_sunny_outlined), findsNothing);
      expect(find.byIcon(Icons.music_note_rounded), findsNothing);
      expect(find.byIcon(Icons.music_off_rounded), findsNothing);
    });

    testWidgets('warm and music on', (tester) async {
      await _pump(
        tester,
        RidePreferencesCard(prefs: _prefs(comfort: {'temperature': 'warm', 'music': 'on'})),
      );
      expect(find.text('Prefers warm'), findsOneWidget);
      expect(find.text('Music on'), findsOneWidget);
      expect(find.byIcon(Icons.wb_sunny_outlined), findsOneWidget);
      expect(find.byIcon(Icons.music_note_rounded), findsOneWidget);
    });
  });

  group('nothing to show', () {
    testWidgets('all no_preference and no needs draws nothing at all', (tester) async {
      await _pump(
        tester,
        RidePreferencesCard(
          prefs: _prefs(
            comfort: {'temperature': 'no_preference', 'conversation': 'no_preference', 'music': 'no_preference'},
            needs: [],
          ),
        ),
      );
      expect(find.byType(RideCard), findsNothing);
      expect(find.byKey(RidePreferencesCard.comfortKey), findsNothing);
      expect(find.byKey(RidePreferencesCard.accessibilityKey), findsNothing);
      expect(find.text('RIDER PREFERENCES'), findsNothing);
      expect(find.byType(Icon), findsNothing);
    });

    testWidgets('an older server (no keys) draws nothing', (tester) async {
      await _pump(tester, RidePreferencesCard(prefs: _prefs()));
      expect(find.byType(RideCard), findsNothing);
      expect(find.byType(Icon), findsNothing);
    });
  });

  group('accessibility block', () {
    testWidgets('is its own block, titled, listing every need in the server\'s words', (tester) async {
      await _pump(
        tester,
        RidePreferencesCard(
          prefs: _prefs(
            comfort: {'temperature': 'cool'},
            needs: [wheelchair, extraTime],
          ),
        ),
      );
      final block = find.byKey(RidePreferencesCard.accessibilityKey);
      expect(block, findsOneWidget);
      expect(find.descendant(of: block, matching: find.text('Accessibility needs')), findsOneWidget);
      expect(find.descendant(of: block, matching: find.text('Wheelchair - needs space to load it')), findsOneWidget);
      expect(find.descendant(of: block, matching: find.text('Needs extra time to get in and out')), findsOneWidget);
      // the comfort chips are in a different block
      expect(find.descendant(of: block, matching: find.text('Prefers cool')), findsNothing);
      expect(find.descendant(of: find.byKey(RidePreferencesCard.comfortKey), matching: find.text('Prefers cool')),
          findsOneWidget);
      expect(find.descendant(of: find.byKey(RidePreferencesCard.comfortKey), matching: find.text('Wheelchair - needs space to load it')),
          findsNothing);
    });

    testWidgets('comes first, above the comfort chips', (tester) async {
      await _pump(
        tester,
        RidePreferencesCard(prefs: _prefs(comfort: {'music': 'on'}, needs: [wheelchair])),
      );
      final a = tester.getTopLeft(find.byKey(RidePreferencesCard.accessibilityKey)).dy;
      final c = tester.getTopLeft(find.byKey(RidePreferencesCard.comfortKey)).dy;
      expect(a, lessThan(c));
    });

    testWidgets('shows alone when only needs were sent (no comfort card)', (tester) async {
      await _pump(tester, RidePreferencesCard(prefs: _prefs(needs: [wheelchair])));
      expect(find.byKey(RidePreferencesCard.accessibilityKey), findsOneWidget);
      expect(find.byKey(RidePreferencesCard.comfortKey), findsNothing);
      expect(find.text('RIDER PREFERENCES'), findsNothing);
    });

    for (final brightness in Brightness.values) {
      testWidgets('is high-contrast in the ${brightness.name} theme (text on its fill >= 7:1)', (tester) async {
        await _pump(
          tester,
          RidePreferencesCard(prefs: _prefs(needs: [wheelchair])),
          brightness: brightness,
        );
        final box = tester.widget<Container>(find.byKey(RidePreferencesCard.accessibilityKey));
        final fill = ((box.decoration! as BoxDecoration).color)!;
        final texts = tester.widgetList<Text>(find.descendant(
          of: find.byKey(RidePreferencesCard.accessibilityKey),
          matching: find.byType(Text),
        ));
        expect(texts, isNotEmpty);
        for (final t in texts) {
          expect(_contrast(t.style!.color!, fill), greaterThanOrEqualTo(7), reason: t.data);
        }
        // and the block is visibly fenced off
        expect(((box.decoration! as BoxDecoration).border! as Border).top.width, greaterThanOrEqualTo(2));
      });
    }

    testWidgets('a screen reader hears it as one labelled block', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, RidePreferencesCard(prefs: _prefs(needs: [wheelchair, extraTime])));
      expect(
        find.bySemanticsLabel(
          'Accessibility needs: Wheelchair - needs space to load it, Needs extra time to get in and out',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('badge for the collapsed sheet', () {
    testWidgets('says there are needs without saying which', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, const AccessibilityBadge());
      expect(find.byIcon(Icons.accessible_rounded), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('accessibility needs')), findsOneWidget);
      expect(find.textContaining('heelchair'), findsNothing);
      handle.dispose();
    });
  });
}
