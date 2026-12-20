import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:riden_driver_app/models/lost_item.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_chat_controller.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_chat_screen.dart';

import 'support/lost_item_fakes.dart';

/// Renders the real screen over a controller with fakes. Checks what the
/// driver sees and does, not just the state machine behind it.
void main() {
  setUpAll(() {
    // No network in tests: use the fallback font rather than fetching Poppins.
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  late FakeLostItemRepo repo;
  late FakePoller poller;
  late List<String> toasts;

  Future<LostItemChatController> pump(
    WidgetTester tester, {
    LostItemCase? thread,
  }) async {
    repo = FakeLostItemRepo()..thread = thread ?? makeCase(chatEnabled: false);
    poller = FakePoller();
    toasts = [];
    final c = LostItemChatController(
      rideId: 'ride-1',
      repo: repo,
      realtime: FakeRealtime(),
      now: () => t0,
      periodic: poller.create,
      toast: (title, message) => toasts.add('$title | $message'),
      onIncomingMessage: () {},
    );
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => GetMaterialApp(
          theme: ThemeData.dark(),
          home: LostItemChatScreen(rideId: 'ride-1', controller: c),
        ),
      ),
    );
    await c.start();
    await tester.pump();
    return c;
  }

  Finder inputField() => find.byType(TextField);

  testWidgets(
    'shows the pinned item card, both kinds of bubble, and the input',
    (tester) async {
      final c = await pump(
        tester,
        thread: makeCase(
          chatEnabled: false,
          messages: [
            msg('a', 'passenger', 'I think I left my wallet', minute: 1),
            msg('b', 'driver', 'Let me check the back seat', minute: 2),
          ],
        ),
      );
      expect(find.text('Black wallet with a blue card'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget, reason: 'status chip');
      expect(find.text('Mark as resolved'), findsOneWidget);
      expect(find.text('I think I left my wallet'), findsOneWidget);
      expect(find.text('Let me check the back seat'), findsOneWidget);
      expect(find.text('Case LI-0001'), findsOneWidget);
      expect(find.text('Case closed'), findsNothing);
      expect(tester.widget<TextField>(inputField()).enabled, isTrue);

      // The driver's bubble is on the right, the passenger's on the left.
      final mine = tester
          .getTopLeft(find.text('Let me check the back seat'))
          .dx;
      final theirs = tester
          .getTopLeft(find.text('I think I left my wallet'))
          .dx;
      expect(mine, greaterThan(theirs));
      c.shutdown();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a resolved case shows "Case closed" and disables the input', (
    tester,
  ) async {
    final c = await pump(tester, thread: makeCase(status: 'resolved'));
    expect(find.text('Case closed'), findsOneWidget);
    expect(find.text('This case was marked as resolved.'), findsOneWidget);
    expect(find.text('Mark as resolved'), findsNothing);
    expect(tester.widget<TextField>(inputField()).enabled, isFalse);
    c.shutdown();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an expired case shows "Case closed" with the expiry wording', (
    tester,
  ) async {
    final c = await pump(tester, thread: makeCase(status: 'expired'));
    expect(find.text('Case closed'), findsOneWidget);
    expect(find.text('This chat has expired.'), findsOneWidget);
    expect(tester.widget<TextField>(inputField()).enabled, isFalse);
    c.shutdown();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sending clears the box; a failed send keeps the text', (
    tester,
  ) async {
    final c = await pump(tester);

    repo.sendFailure = const LostItemFailure(
      LostItemFailureKind.network,
      'Check your connection.',
    );
    await tester.enterText(inputField(), 'I will wait by the curb');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    await tester.pump();

    expect(toasts.single, 'Message not sent | Check your connection.');
    expect(
      find.text('I will wait by the curb'),
      findsOneWidget,
      reason: 'the text is still in the box',
    );
    expect(c.messages, isEmpty);

    repo.sendFailure = null;
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    await tester.pump();
    expect(repo.sent, ['I will wait by the curb', 'I will wait by the curb']);
    expect(tester.widget<TextField>(inputField()).controller!.text, isEmpty);
    expect(
      find.text('I will wait by the curb'),
      findsOneWidget,
      reason: 'now a bubble',
    );
    c.shutdown();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Mark as resolved asks first, and "Not yet" leaves the case open',
    (tester) async {
      final c = await pump(tester);
      await tester.tap(find.text('Mark as resolved'));
      await tester.pumpAndSettle();
      expect(find.text('Mark as resolved?'), findsOneWidget);

      await tester.tap(find.text('Not yet'));
      await tester.pumpAndSettle();
      expect(repo.resolveCalls, 0);
      expect(c.chatClosed, isFalse);

      await tester.tap(find.text('Mark as resolved'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark resolved'));
      await tester.pumpAndSettle();
      expect(repo.resolveCalls, 1);
      expect(find.text('Case closed'), findsOneWidget);
      expect(tester.widget<TextField>(inputField()).enabled, isFalse);
      c.shutdown();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a failed first load offers Try again', (tester) async {
    repo = FakeLostItemRepo()
      ..fetchFailure = const LostItemFailure(
        LostItemFailureKind.network,
        'Check your connection and try again.',
      );
    poller = FakePoller();
    final c = LostItemChatController(
      rideId: 'ride-1',
      repo: repo,
      realtime: FakeRealtime(),
      now: () => t0,
      periodic: poller.create,
      toast: (_, _) {},
      onIncomingMessage: () {},
    );
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, _) => GetMaterialApp(
          theme: ThemeData.dark(),
          home: LostItemChatScreen(rideId: 'ride-1', controller: c),
        ),
      ),
    );
    await c.start();
    await tester.pump();
    expect(find.text('Check your connection and try again.'), findsOneWidget);

    repo.fetchFailure = null;
    repo.thread = makeCase(chatEnabled: false);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Black wallet with a blue card'), findsOneWidget);
    c.shutdown();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new message while the screen is open appears', (tester) async {
    final c = await pump(tester);
    repo.thread = makeCase(
      chatEnabled: false,
      messages: [msg('m1', 'passenger', 'Is it in the back?', minute: 3)],
    );
    poller.tick();
    await tester.pump();
    await tester.pump();
    expect(find.text('Is it in the back?'), findsOneWidget);
    c.shutdown();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('lays out on a small phone with long text, open and closed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(720, 1280); // 360 x 640 logical
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final long = 'A very long description of a lost item ' * 8;
    final text = 'a long message with no break ' * 12;

    for (final status in ['open', 'resolved']) {
      final c = await pump(
        tester,
        thread: makeCase(
          status: status,
          chatEnabled: false,
          description: long,
          messages: [
            msg('a', 'passenger', text, minute: 1),
            msg('b', 'driver', text, minute: 2),
            msg('c', 'passenger', 'short', minute: 3),
          ],
        ),
      );
      expect(tester.takeException(), isNull, reason: status);

      // Keyboard up (about 300 logical px): still lays out.
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$status with keyboard');
      tester.view.resetViewInsets();
      await tester.pump();
      c.shutdown();
      await tester.pumpWidget(const SizedBox());
    }
  });
}
