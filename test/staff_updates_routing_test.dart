// Staff updates from the console reach the driver app: a profile change
// approved / rejected, a name changed by support, a complaint reply or
// status change. Push and socket frame both refresh the affected data.
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/complaint_controller.dart';
import 'package:riden_driver_app/services/driver_socket_service.dart';
import 'package:riden_driver_app/services/notification_router.dart';

void main() {
  final account = <String>[];
  final complaints = <String>[];

  setUp(() {
    account.clear();
    complaints.clear();
    NotificationRouter.accountRefresher = account.add;
    NotificationRouter.complaintRefresher = complaints.add;
  });

  tearDownAll(() {
    NotificationRouter.accountRefresher = (_) {};
    NotificationRouter.complaintRefresher = ComplaintController.onComplaintChanged;
  });

  group('pushes', () {
    for (final kind in ['profile_change_reviewed', 'driver_name_updated']) {
      test('$kind refreshes the account and keeps the banner', () {
        final handled = NotificationRouter.handle(RemoteMessage(
          data: {'type': kind, 'request_id': 'r1', 'status': 'approved'},
        ));
        // false: the foreground handler still shows its snackbar.
        expect(handled, isFalse);
        expect(account, [kind]);
        expect(complaints, isEmpty);
      });
    }

    for (final kind in ['complaint_message', 'complaint_status']) {
      test('$kind reloads that complaint', () {
        expect(
          NotificationRouter.handle(RemoteMessage(
            data: {'type': kind, 'complaint_id': 'c9', 'status': 'closed'},
          )),
          isFalse,
        );
        expect(complaints, ['c9']);
        expect(account, isEmpty);
      });
    }

    test('a tap (bell row / opened push) refreshes the same way', () {
      NotificationRouter.openFromData(
          {'type': 'complaint_status', 'complaint_id': 'c1'});
      NotificationRouter.openFromData({'type': 'driver_name_updated'});
      expect(complaints, ['c1']);
      expect(account, ['driver_name_updated']);
    });
  });

  group('socket frames', () {
    test('complaint_status (keyed by event or type) reloads the complaint', () {
      DriverSocketService.I.handleFrameForTest({
        'event': 'complaint_status',
        'complaint_id': 'c2',
        'complaint_number': 'C-0002',
        'status': 'resolved',
      });
      DriverSocketService.I.handleFrameForTest(
          {'type': 'complaint_status', 'complaint_id': 'c3', 'status': 'closed'});
      expect(complaints, ['c2', 'c3']);
    });

    test('profile_change_reviewed re-reads requests and profile', () {
      DriverSocketService.I.handleFrameForTest({
        'event': 'profile_change_reviewed',
        'type': 'profile_change_reviewed',
        'request_id': 'r1',
        'status': 'rejected',
        'review_note': 'Name must match your licence',
      });
      expect(account, ['profile_change_reviewed']);
    });
  });

  group('latest rejected change request', () {
    final now = DateTime.utc(2026, 12, 16, 12);
    Map<String, dynamic> req(String id, String status,
            {String? reviewed, String? created}) =>
        {
          'id': id,
          'status': status,
          'review_note': 'note $id',
          'reviewed_at': ?reviewed,
          'created_at': ?created,
        };

    test('the newest rejection within 14 days, with its note', () {
      final r = AuthController.latestRejectedChangeRequest([
        req('a', 'rejected', reviewed: '2026-12-10T10:00:00Z'),
        req('b', 'rejected', reviewed: '2026-12-14T10:00:00'),
        req('c', 'approved', reviewed: '2026-12-01T10:00:00Z',
            created: '2026-11-30T10:00:00Z'),
      ], now);
      expect(r?['id'], 'b');
      expect(r?['review_note'], 'note b');
    });

    test('older than 14 days, or no reviewed_at: nothing', () {
      expect(
        AuthController.latestRejectedChangeRequest([
          req('a', 'rejected', reviewed: '2026-11-30T10:00:00Z'),
          req('b', 'rejected'),
        ], now),
        isNull,
      );
    });

    test('a later submission (pending or approved) supersedes it', () {
      for (final status in ['pending', 'approved']) {
        expect(
          AuthController.latestRejectedChangeRequest([
            req('a', 'rejected', reviewed: '2026-12-10T10:00:00Z'),
            req('b', status, created: '2026-12-11T10:00:00Z'),
          ], now),
          isNull,
          reason: status,
        );
      }
      // A cancelled one does not.
      expect(
        AuthController.latestRejectedChangeRequest([
          req('a', 'rejected', reviewed: '2026-12-10T10:00:00Z'),
          req('b', 'cancelled', created: '2026-12-11T10:00:00Z'),
        ], now)?['id'],
        'a',
      );
    });
  });
}
