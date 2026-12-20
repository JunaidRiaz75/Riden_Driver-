// Phase K Item 9 F1: every offer arrives as a socket frame AND an urgent
// `ride_offer` push (plus the /available poll). One offer must make one card:
// the socket frame and the foreground push take the same path and dedupe by
// ride id; a tapped push re-reads /available; an expired push is ignored.

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/services/notification_router.dart';
import 'package:riden_driver_app/services/ride_offer_inbox.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;

  late DateTime now;
  late RideOfferInbox inbox;
  late List<Map<String, dynamic>> recorded;
  late int refreshes;

  setUp(() {
    now = DateTime.utc(2026, 10, 10, 12);
    inbox = RideOfferInbox(clock: () => now);
    recorded = [];
    refreshes = 0;
    inbox.recordHook = recorded.add;
    inbox.refreshHook = () => refreshes++;
    RideOfferInbox.I = inbox;
  });

  // What the API sends: FCM data values are strings.
  Map<String, dynamic> push({String ride = 'r1', int inSeconds = 10}) => {
        'type': 'ride_offer',
        'event': 'ride_offer',
        'ride_id': ride,
        'offer_id': '$ride:1',
        'offer_expires_at':
            now.add(Duration(seconds: inSeconds)).toIso8601String(),
        'offer_timeout_seconds': '10',
        'driver_earning_estimate': '23.16',
        'currency': 'CAD',
        'pickup_eta_minutes': '4.2',
        'pickup_distance_km': '1.23',
        'stop_count': '2',
        'is_class_upgrade': 'false',
      };

  Map<String, dynamic> frame({String ride = 'r1'}) => {
        'event': 'ride_offer',
        'ride_id': ride,
        'offer_expires_at':
            now.add(const Duration(seconds: 10)).toIso8601String(),
        'offer_timeout_seconds': 10,
        'driver_earning_estimate': 23.16,
        'stops': const [],
      };

  test('socket frame then foreground push: one fetch, one window', () {
    expect(inbox.receive(frame(), source: OfferSignal.socket), isTrue);
    expect(inbox.receive(push(), source: OfferSignal.push), isTrue);
    expect(refreshes, 1);
    expect(recorded.length, 1);
    expect(inbox.isOpen('r1'), isTrue);
  });

  test('push first then socket frame: still one', () {
    inbox.receive(push(), source: OfferSignal.push);
    inbox.receive(frame(), source: OfferSignal.socket);
    expect(refreshes, 1);
    // The push's string numbers are normalised for the offer window.
    expect(recorded.single['offer_timeout_seconds'], 10);
    expect(recorded.single['driver_earning_estimate'], 23.16);
  });

  test('a different ride is its own offer', () {
    inbox.receive(push(ride: 'r1'), source: OfferSignal.push);
    inbox.receive(push(ride: 'r2'), source: OfferSignal.push);
    expect(refreshes, 2);
  });

  test('the same ride offered again after its window is a new offer', () {
    inbox.receive(push(), source: OfferSignal.push);
    now = now.add(const Duration(seconds: 11));
    expect(inbox.isOpen('r1'), isFalse);
    inbox.receive(push(), source: OfferSignal.push);
    expect(refreshes, 2);
  });

  // Past offer_expires_at by more than any plausible clock skew (P4-03).
  test('an expired push is ignored (consumed, nothing fetched)', () {
    expect(inbox.receive(push(inSeconds: -90), source: OfferSignal.push), isTrue);
    expect(inbox.receive(push(inSeconds: -90), source: OfferSignal.pushOpened),
        isTrue);
    expect(refreshes, 0);
    expect(recorded, isEmpty);
  });

  test('a tapped push re-reads /available even after the socket had it', () {
    inbox.receive(frame(), source: OfferSignal.socket);
    inbox.receive(push(), source: OfferSignal.pushOpened);
    expect(refreshes, 2);
    expect(recorded.length, 1);
  });

  test('no ride id is not an offer', () {
    expect(inbox.receive({'type': 'ride_offer'}, source: OfferSignal.push),
        isFalse);
    expect(refreshes, 0);
  });

  test('clear forgets seen offers (logout)', () {
    inbox.receive(push(), source: OfferSignal.push);
    inbox.clear();
    expect(inbox.isOpen('r1'), isFalse);
  });

  group('NotificationRouter', () {
    test('a foreground ride_offer push takes the offer path', () {
      expect(NotificationRouter.handle(RemoteMessage(data: push())), isTrue);
      expect(NotificationRouter.handle(RemoteMessage(data: push())), isTrue);
      expect(refreshes, 1);
    });

    test('a background tap and a cold start re-read /available', () {
      NotificationRouter.handle(RemoteMessage(data: push()), opened: true);
      expect(refreshes, 1);
      NotificationRouter.holdLaunchMessage(RemoteMessage(data: push(ride: 'r9')));
      NotificationRouter.dispatchPending();
      expect(refreshes, 2);
    });

    test('an expired offer tap does nothing', () {
      NotificationRouter.handle(RemoteMessage(data: push(inSeconds: -90)),
          opened: true);
      expect(refreshes, 0);
    });

    test('kind is recognised by type or event', () {
      expect(RideOfferInbox.isKind({'type': 'ride_offer'}), isTrue);
      expect(RideOfferInbox.isKind({'event': 'ride_offer'}), isTrue);
      expect(RideOfferInbox.isKind({'type': 'ride_offer_expired'}), isFalse);
    });
  });
}
