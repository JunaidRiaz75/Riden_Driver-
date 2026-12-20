import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Menu/Document/document_expiry_notice.dart';
import 'package:riden_driver_app/services/document_expiry_push.dart';
import 'package:riden_driver_app/services/notification_router.dart';

RemoteMessage _push({
  String type = 'document_expiring',
  String doc = 'drivers_license',
  String days = '7',
  String? action = 'open_documents',
  String? id,
  String? title,
  String? body,
  bool useEventKey = false,
}) {
  final data = <String, dynamic>{
    useEventKey ? 'event' : 'type': type,
    'doc': doc,
    'days_left': days,
  };
  if (action != null) data['action'] = action;
  return RemoteMessage(
    messageId: id,
    notification: (title != null || body != null)
        ? RemoteNotification(title: title, body: body)
        : null,
    data: data,
  );
}

void main() {
  final originalBusy = DocumentExpiryPush.isBusy;
  final originalHook = DocumentExpiryPush.openDocumentsHook;
  final originalNotice = DocumentExpiryPush.showNotice;
  final originalNow = DocumentExpiryPush.now;

  late int opened;
  late List<DocumentExpiryNotice> notices;
  late bool busy;
  late bool canOpen;
  late DateTime clock;

  setUp(() {
    opened = 0;
    notices = [];
    busy = false;
    canOpen = true;
    clock = DateTime.utc(2026, 10, 3, 12);
    DocumentExpiryPush.isBusy = () => busy;
    DocumentExpiryPush.openDocumentsHook = () {
      if (!canOpen) return false;
      opened++;
      return true;
    };
    DocumentExpiryPush.showNotice = notices.add;
    DocumentExpiryPush.now = () => clock;
    DocumentExpiryPush.resetForTest();
    NotificationRouter.dispatchPending(); // drain any held launch message
  });

  tearDown(() {
    DocumentExpiryPush.isBusy = originalBusy;
    DocumentExpiryPush.openDocumentsHook = originalHook;
    DocumentExpiryPush.showNotice = originalNotice;
    DocumentExpiryPush.now = originalNow;
  });

  group('payload recognition', () {
    test('document_expiring from "type" or "event"', () {
      expect(
        DocumentExpiryPush.isDocumentExpiringKind('document_expiring'),
        isTrue,
      );
      expect(
        DocumentExpiryPush.isDocumentExpiringKind('document_request'),
        isFalse,
      );
      expect(DocumentExpiryPush.isDocumentExpiringKind('ride'), isFalse);
      expect(NotificationRouter.isDocumentExpiring(_push().data), isTrue);
      expect(
        NotificationRouter.isDocumentExpiring(_push(useEventKey: true).data),
        isTrue,
      );
      expect(
        NotificationRouter.isDocumentExpiring({'type': 'tip_received'}),
        isFalse,
      );
    });

    test('other payloads are untouched', () {
      expect(
        NotificationRouter.handleDocumentExpiry({
          'type': 'docqc_retake',
        }, opened: true),
        isFalse,
      );
      expect(opened, 0);
      expect(notices, isEmpty);
    });
  });

  group('tap and cold start (the driver chose to look)', () {
    test('a tap on the notification opens the Documents sheet', () {
      final handled = NotificationRouter.handle(_push(), opened: true);
      expect(handled, isTrue);
      expect(opened, 1);
      expect(notices, isEmpty, reason: 'no notice on top of the sheet');
    });

    test('cold start is held until a screen exists, then opens it once', () {
      NotificationRouter.holdLaunchMessage(_push());
      expect(NotificationRouter.hasPending, isTrue);
      expect(opened, 0, reason: 'nothing happens before HomeScreen is up');

      NotificationRouter.dispatchPending();
      expect(opened, 1);
      NotificationRouter.dispatchPending(); // consumed
      expect(opened, 1);
    });

    test('a tap in the bell opens it too', () {
      expect(NotificationRouter.openFromData(_push().data), isTrue);
      expect(opened, 1);
    });

    test('mid-ride a tap is the notice only — the screen is never taken', () {
      busy = true;
      final handled = NotificationRouter.handle(_push(), opened: true);
      expect(handled, isTrue);
      expect(opened, 0);
      expect(notices, hasLength(1));
      expect(notices.single.canOpen, isFalse);
      expect(notices.single.message, contains('after your ride'));
    });

    test('a cold start into a ride is the notice only as well', () {
      busy = true;
      NotificationRouter.holdLaunchMessage(_push());
      NotificationRouter.dispatchPending();
      expect(opened, 0);
      expect(notices.single.canOpen, isFalse);
    });

    test('with no HomeScreen to open on it falls back to the notice', () {
      canOpen = false;
      final handled = NotificationRouter.handle(_push(), opened: true);
      expect(handled, isTrue);
      expect(opened, 0);
      expect(notices.single.canOpen, isFalse);
    });

    test('the same tap delivered twice opens once', () {
      NotificationRouter.handle(_push(), opened: true);
      clock = clock.add(const Duration(seconds: 1));
      NotificationRouter.handle(_push(), opened: true);
      expect(opened, 1);
      clock = clock.add(const Duration(seconds: 10));
      NotificationRouter.handle(_push(), opened: true);
      expect(opened, 2, reason: 'a later, deliberate tap still works');
    });
  });

  group('foreground (the app is open)', () {
    test('a dismissible notice with an Open action; no navigation', () {
      final handled = NotificationRouter.handle(_push(id: 'fcm-1', days: '7'));
      expect(handled, isTrue, reason: 'consumed: no generic snackbar on top');
      expect(opened, 0);
      expect(notices, hasLength(1));
      expect(notices.single.canOpen, isTrue);
      expect(notices.single.title, 'Document reminder');
      expect(notices.single.message, 'Your Drivers license expires in 7 days.');

      notices.single.onOpen!(); // the driver taps "Open"
      expect(opened, 1);
    });

    test('the server-written notification text wins when it is there', () {
      NotificationRouter.handle(
        _push(
          id: 'fcm-2',
          title: 'Document reminder',
          body: "Your Driver's licence expires in 7 days.",
        ),
      );
      expect(
        notices.single.message,
        "Your Driver's licence expires in 7 days.",
      );
    });

    test('never takes over a ride: notice only, no Open action', () {
      busy = true;
      NotificationRouter.handle(_push(id: 'fcm-3'));
      expect(opened, 0);
      expect(notices.single.canOpen, isFalse);
      expect(notices.single.message, contains('after your ride'));
    });

    test('Open re-checks busy at tap time (a ride may have started)', () {
      NotificationRouter.handle(_push(id: 'fcm-4'));
      busy = true;
      notices.single.onOpen!();
      expect(opened, 0);
      expect(notices, hasLength(2), reason: 'a "after your ride" notice');
      expect(notices.last.canOpen, isFalse);
    });

    test('the same push (same message id) shows one notice', () {
      NotificationRouter.handle(_push(id: 'fcm-5'));
      clock = clock.add(const Duration(minutes: 2));
      NotificationRouter.handle(_push(id: 'fcm-5'));
      expect(notices, hasLength(1));
    });

    test('a different threshold for the same document is a new notice', () {
      NotificationRouter.handle(_push(id: 'a', days: '30'));
      NotificationRouter.handle(_push(id: 'b', days: '7'));
      expect(notices, hasLength(2));
    });

    test('an action the app does not know offers no Open', () {
      NotificationRouter.handle(_push(id: 'x', action: 'something_else'));
      expect(notices.single.canOpen, isFalse);
      NotificationRouter.handle(
        _push(id: 'y', action: 'something_else'),
        opened: true,
      );
      expect(opened, 0);
    });

    test('a push without an action still opens documents (the default)', () {
      NotificationRouter.handle(_push(id: 'z', action: null), opened: true);
      expect(opened, 1);
    });
  });

  group('copy', () {
    test('names only the document and the days', () {
      String msg(String doc, String days) {
        NotificationRouter.handle(_push(id: '$doc$days', doc: doc, days: days));
        return notices.last.message;
      }

      expect(
        msg('drivers_license', '30'),
        'Your Drivers license expires in 30 days.',
      );
      expect(
        msg('vehicle_insurance', '1'),
        'Your Vehicle insurance expires in 1 day.',
      );
      expect(
        msg('vehicle_insurance', '0'),
        'Your Vehicle insurance expires today.',
      );
      expect(
        msg('police-check', '-1'),
        'Your Police check has expired. Please upload a renewed copy.',
      );
      expect(notices.last.title, 'Document expired');
    });

    test('a payload with no document or day count still says something', () {
      DocumentExpiryPush.handle(
        kind: 'document_expiring',
        data: {'type': 'document_expiring'},
        opened: false,
      );
      expect(notices.single.message, 'A document is expiring soon.');
    });

    test('documentName', () {
      expect(
        DocumentExpiryPush.documentName('drivers_license'),
        'Drivers license',
      );
      expect(DocumentExpiryPush.documentName('police-check'), 'Police check');
      expect(DocumentExpiryPush.documentName(''), 'document');
    });
  });
}
