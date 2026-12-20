// Staff messages to drivers (2026-12-10, design C in
// design-previews/driver-staff-message.html):
// - parsing GET /drivers/me/staff-messages items and their action;
// - the ack sent for each button (shown on display, later / reply / action);
// - each action type routed to its screen, with Documents as the fallback;
// - one pop-up at a time, Later shows the next, never over a ride;
// - the `staff_message` push reads the messages and shows the pop-up;
// - the pop-up itself (label, title, body, buttons).

import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/models/staff_message.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/services/staff_messages.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/staff_message_popup.dart';

Map<String, dynamic> _msg(String id, {Object? action, String? title}) => {
  'id': id,
  'driver_id': 'd1',
  'title': ?title,
  'body': 'Body of $id',
  'action': action,
  'created_by_name': 'Priya',
  'created_at': '2026-12-10T10:00:00Z',
  'first_shown_at': null,
  'resolved_at': null,
  'resolution': null,
  'push_sent': true,
  'ticket_id': 't1',
};

/// Records every call; [canOpen] decides what each target answers.
class _FakeNav implements StaffMessageNavigator {
  _FakeNav({this.canOpen = const {}});

  final Set<String> canOpen;
  final calls = <String>[];

  bool _hit(String name) {
    calls.add(name);
    return canOpen.contains(name.split(':').first);
  }

  @override
  bool openDocument(String key, {String? vehicleId}) =>
      _hit('document:$key${vehicleId == null ? '' : '@$vehicleId'}');
  @override
  bool openDocuments() => _hit('documents');
  @override
  bool addVehicle() => _hit('addVehicle');
  @override
  bool profilePhoto() => _hit('profilePhoto');
  @override
  bool legalAgreements() => _hit('legal');
  @override
  bool bankDetails() => _hit('bank');
  @override
  bool openSupportChat() => _hit('supportChat');
}

const _all = {
  'document',
  'documents',
  'addVehicle',
  'profilePhoto',
  'legal',
  'bank',
  'supportChat',
};

/// A scripted server: [items] is what GET returns; acks are recorded.
class _Server {
  List<Map<String, dynamic>> items = [];
  int status = 200;
  bool throwOnGet = false;
  int gets = 0;
  final acks = <String>[];

  StaffMessagesApi api() => StaffMessagesApi(
    get: (url) async {
      gets++;
      expect(url.path, endsWith('/drivers/me/staff-messages'));
      if (throwOnGet) throw Exception('offline');
      return http.Response(jsonEncode({'items': items}), status);
    },
    post: (url, body) async {
      final id = url.pathSegments[url.pathSegments.length - 2];
      expect(url.pathSegments.last, 'ack');
      acks.add('$id:${jsonDecode(body)['result']}');
      return http.Response(jsonEncode({'id': id}), 200);
    },
  );
}

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('parsing', () {
    test('a message with an upload action for a vehicle document', () {
      final m = StaffMessage.parse(_msg('m1', title: 'Inspection', action: {
        'type': 'upload_document',
        'key': 'vehicle_inspection',
        'vehicle_id': 'v9',
        'label': 'Upload vehicle inspection',
      }))!;
      expect(m.id, 'm1');
      expect(m.title, 'Inspection');
      expect(m.body, 'Body of m1');
      expect(m.action!.type, StaffActionType.uploadDocument);
      expect(m.action!.key, 'vehicle_inspection');
      expect(m.action!.vehicleId, 'v9');
      expect(m.action!.label, 'Upload vehicle inspection');
    });

    test('defaults: title, no action, every action type, odd shapes', () {
      final m = StaffMessage.parse(_msg('m1'))!;
      expect(m.title, StaffMessage.defaultTitle);
      expect(m.action, isNull);

      for (final t in StaffActionType.values) {
        final a = StaffMessageAction.parse({'type': t.wire, 'key': 'k', 'label': 'L'})!;
        expect(a.type, t);
      }
      // No label: a sensible default.
      expect(StaffMessageAction.parse({'type': 'bank_details'})!.label, 'Bank details');
      // An upload without a key can only open the list.
      expect(StaffMessageAction.parse({'type': 'upload_document', 'label': 'x'})!.type,
          StaffActionType.openDocuments);
      // A newer server's type: Documents with its label; nothing without one.
      expect(StaffMessageAction.parse({'type': 'selfie', 'label': 'Go'})!.type,
          StaffActionType.openDocuments);
      expect(StaffMessageAction.parse({'type': 'selfie'}), isNull);
      expect(StaffMessageAction.parse('nope'), isNull);

      // No id / no body: dropped. Order kept (oldest first).
      final list = StaffMessage.parseList({
        'items': [_msg('a'), {'id': '', 'body': 'x'}, {'id': 'b'}, 'junk', _msg('c')],
      })!;
      expect(list.map((m) => m.id), ['a', 'c']);
      expect(StaffMessage.parseList({'detail': 'Not Found'}), isNull);
      expect(StaffMessage.parseList([_msg('z')])!.single.id, 'z');
    });

    test('the API never throws: offline / 404 are null, ack failure false', () async {
      final s = _Server()..throwOnGet = true;
      expect(await s.api().fetch(), isNull);
      s
        ..throwOnGet = false
        ..status = 404;
      expect(await s.api().fetch(), isNull);
      final failing = StaffMessagesApi(
        get: (_) async => http.Response('{}', 200),
        post: (_, _) async => throw Exception('offline'),
      );
      expect(await failing.ack('m1', StaffAck.later), isFalse);
    });
  });

  group('routing', () {
    StaffMessageAction a(String type, {String? key, String? vehicleId}) =>
        StaffMessageAction.parse({
          'type': type,
          'key': key,
          'vehicle_id': vehicleId,
          'label': 'Go',
        })!;

    test('each action type opens its own screen', () {
      final cases = {
        a('upload_document', key: 'licence'): 'document:licence',
        a('upload_document', key: 'inspection', vehicleId: 'v1'): 'document:inspection@v1',
        a('open_documents'): 'documents',
        a('add_vehicle'): 'addVehicle',
        a('profile_photo'): 'profilePhoto',
        a('legal_agreements'): 'legal',
        a('bank_details'): 'bank',
      };
      for (final e in cases.entries) {
        final nav = _FakeNav(canOpen: _all);
        expect(StaffMessages.route(e.key, nav), isTrue);
        expect(nav.calls, [e.value], reason: e.key.type.wire);
      }
    });

    test("a target that can't open falls back to Documents", () {
      final nav = _FakeNav(canOpen: {'documents'});
      expect(StaffMessages.route(a('add_vehicle'), nav), isTrue);
      expect(nav.calls, ['addVehicle', 'documents']);

      final none = _FakeNav();
      expect(StaffMessages.route(a('open_documents'), none), isFalse);
      expect(none.calls, ['documents']); // not twice
      expect(StaffMessages.route(null, none), isFalse);
    });
  });

  group('the pop-up flow', () {
    late _Server server;
    late _FakeNav nav;
    late List<String> presented;
    late Map<String, StaffMessageChoice?> answers;
    late bool busy;
    late StaffMessages sm;

    setUp(() {
      server = _Server();
      nav = _FakeNav(canOpen: _all);
      presented = [];
      answers = {};
      busy = false;
      sm = StaffMessages(
        api: server.api(),
        present: (m) async {
          presented.add(m.id);
          return answers[m.id];
        },
        isBusy: () => busy,
      )..deferPoll = const Duration(milliseconds: 10);
    });

    tearDown(() => sm.resetForTest());

    test('nothing without a signed-in screen; silent on network errors', () async {
      server.items = [_msg('m1')];
      await sm.check();
      expect(server.gets, 0);
      sm.attach(nav);
      server.throwOnGet = true;
      await sm.check();
      expect(presented, isEmpty);
    });

    test('shown, then Later: acked, next message shows, Later stays away', () async {
      server.items = [_msg('m1'), _msg('m2')];
      answers = {'m1': StaffMessageChoice.later, 'm2': StaffMessageChoice.later};
      sm.attach(nav);
      await sm.check();
      await _settle();
      expect(presented, ['m1', 'm2']); // one after the other, oldest first
      expect(server.acks, ['m1:shown', 'm1:later', 'm2:shown', 'm2:later']);
      expect(nav.calls, isEmpty);
      // Still unresolved on the server, but put off until the next app open.
      await sm.check();
      await _settle();
      expect(presented, ['m1', 'm2']);
    });

    test('Reply acks reply and opens Instant Support; the next waits', () async {
      server.items = [_msg('m1'), _msg('m2')];
      answers = {'m1': StaffMessageChoice.reply};
      sm.attach(nav);
      await sm.check();
      await _settle();
      expect(server.acks, ['m1:shown', 'm1:reply']);
      expect(nav.calls, ['supportChat']);
      expect(presented, ['m1']);
    });

    test('the action button acks action and opens the document', () async {
      server.items = [
        _msg('m1', action: {
          'type': 'upload_document',
          'key': 'vehicle_inspection',
          'vehicle_id': 'v9',
          'label': 'Upload vehicle inspection',
        }),
      ];
      answers = {'m1': StaffMessageChoice.action};
      sm.attach(nav);
      await sm.check();
      await _settle();
      expect(server.acks, ['m1:shown', 'm1:action']);
      expect(nav.calls, ['document:vehicle_inspection@v9']);
    });

    test('a dismissed pop-up (no choice) counts as Later', () async {
      server.items = [_msg('m1')];
      sm.attach(nav);
      await sm.check();
      await _settle();
      expect(server.acks, ['m1:shown', 'm1:later']);
    });

    test('never stacked: a check while one is open shows nothing more', () async {
      server.items = [_msg('m1'), _msg('m2')];
      final open = Completer<StaffMessageChoice?>();
      sm.present = (m) {
        presented.add(m.id);
        return m.id == 'm1' ? open.future : Future.value(StaffMessageChoice.reply);
      };
      sm.attach(nav);
      unawaited(sm.check());
      await _settle();
      expect(sm.isShowing, isTrue);
      await sm.check(); // a push while m1 is on screen
      await _settle();
      expect(presented, ['m1']);
      open.complete(StaffMessageChoice.later);
      await _settle();
      expect(presented, ['m1', 'm2']);
    });

    test('held back during a ride, shown once it is over', () async {
      server.items = [_msg('m1')];
      answers = {'m1': StaffMessageChoice.later};
      busy = true;
      sm.attach(nav);
      await sm.check();
      await _settle();
      expect(presented, isEmpty);
      expect(server.acks, isEmpty); // not even "shown"
      expect(sm.hasDeferred, isTrue);
      busy = false;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await _settle();
      expect(presented, ['m1']);
      expect(sm.hasDeferred, isFalse);
    });

    test('the latest attached screen gets the buttons', () async {
      final compliance = _FakeNav(canOpen: _all);
      server.items = [_msg('m1')];
      answers = {'m1': StaffMessageChoice.reply};
      sm
        ..attach(nav)
        ..attach(compliance);
      await sm.check();
      await _settle();
      expect(compliance.calls, ['supportChat']);
      expect(nav.calls, isEmpty);
      sm.detach(compliance);
      expect(sm.navigator, same(nav));
    });

    test('back from a long time in the background: Later messages return', () async {
      var now = DateTime(2026, 12, 10, 9);
      sm = StaffMessages(
        api: server.api(),
        present: (m) async {
          presented.add(m.id);
          return StaffMessageChoice.later;
        },
        isBusy: () => false,
        clock: () => now,
      );
      server.items = [_msg('m1')];
      sm.attach(nav);
      await sm.check();
      await _settle();
      expect(presented, ['m1']);
      sm.didChangeAppLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 1));
      sm.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await _settle();
      expect(presented, ['m1']); // a quick switch keeps it put off
      sm.didChangeAppLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(hours: 1));
      sm.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await _settle();
      expect(presented, ['m1', 'm1']);
    });
  });

  group('push', () {
    tearDown(() {
      StaffMessages.I.resetForTest();
      StaffMessages.I = StaffMessages();
    });

    test('a staff_message push (foreground, tap, bell) reads and shows', () async {
      final server = _Server()..items = [_msg('m1')];
      final presented = <String>[];
      StaffMessages.I = StaffMessages(
        api: server.api(),
        present: (m) async {
          presented.add(m.id);
          return StaffMessageChoice.later;
        },
        isBusy: () => false,
      );
      StaffMessages.I.attach(_FakeNav(canOpen: _all));
      final data = {'type': 'staff_message', 'message_id': 'm1'};
      expect(NotificationRouter.isStaffMessage(data), isTrue);
      expect(NotificationRouter.handle(RemoteMessage(data: data)), isTrue);
      await _settle();
      expect(presented, ['m1']);
      expect(server.gets, 1);

      StaffMessages.I.resetForTest();
      StaffMessages.I.attach(_FakeNav(canOpen: _all));
      expect(NotificationRouter.handle(RemoteMessage(data: data), opened: true), isTrue);
      await _settle();
      expect(NotificationRouter.openFromData(data), isTrue);
      await _settle();
      expect(server.gets, 3);
      expect(NotificationRouter.isStaffMessage({'type': 'document_request'}), isFalse);
    });
  });

  group('pop-up widget', () {
    Future<void> pump(WidgetTester tester, StaffMessage m, List<StaffMessageChoice> taps) async {
      AppTypography.useGoogleFonts = false;
      addTearDown(() => AppTypography.useGoogleFonts = true);
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(body: StaffMessagePopup(message: m, onChoice: taps.add)),
        ),
      ));
    }

    testWidgets('label, title, body, the action button, Reply and Later', (tester) async {
      final taps = <StaffMessageChoice>[];
      await pump(
        tester,
        StaffMessage.parse(_msg('m1', action: {
          'type': 'upload_document',
          'key': 'vehicle_inspection',
          'label': 'Upload vehicle inspection',
        }))!,
        taps,
      );
      expect(find.text(StaffMessagePopup.fromLabel), findsOneWidget);
      expect(find.text('Action needed'), findsOneWidget);
      expect(find.text('Body of m1'), findsOneWidget);
      expect(find.text('Upload vehicle inspection'), findsOneWidget);
      await tester.tap(find.text('Upload vehicle inspection'));
      await tester.tap(find.byKey(const Key('staff-message-reply')));
      await tester.tap(find.byKey(const Key('staff-message-later')));
      expect(taps, [
        StaffMessageChoice.action,
        StaffMessageChoice.reply,
        StaffMessageChoice.later,
      ]);
    });

    testWidgets('show(): a dialog that returns the tapped button', (tester) async {
      AppTypography.useGoogleFonts = false;
      addTearDown(() => AppTypography.useGoogleFonts = true);
      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, child) => GetMaterialApp(
          theme: ThemeData.dark(),
          home: const Scaffold(body: SizedBox()),
        ),
      ));
      final result = StaffMessagePopup.show(StaffMessage.parse(_msg('m1'))!);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('staff-message-popup')), findsOneWidget);
      await tester.tap(find.byKey(const Key('staff-message-reply')));
      await tester.pumpAndSettle();
      expect(await result, StaffMessageChoice.reply);
      expect(find.byKey(const Key('staff-message-popup')), findsNothing);
    });

    testWidgets('no action: only Reply and Later', (tester) async {
      await pump(tester, StaffMessage.parse(_msg('m1'))!, []);
      expect(find.byKey(const Key('staff-message-action')), findsNothing);
      expect(find.text('Reply'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
    });
  });
}
