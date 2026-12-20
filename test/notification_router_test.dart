import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/notification_router.dart';

void main() {
  group('payload kind', () {
    test('reads the "event" key used by call pushes', () {
      // The backend's call push sends {"event": "incoming_call", ...}. The app
      // only ever read `type`, so this matched nothing and tapping a call
      // notification did nothing at all.
      expect(
        NotificationRouter.kindOf({'event': 'incoming_call', 'call_id': '1'}),
        'incoming_call',
      );
    });

    test('still reads the "type" key', () {
      expect(NotificationRouter.kindOf({'type': 'incoming_call'}), 'incoming_call');
    });

    test('"type" wins when both are present', () {
      expect(
        NotificationRouter.kindOf({'type': 'a', 'event': 'b'}),
        'a',
      );
    });

    test('a payload with only ids is still recognised as ride-shaped', () {
      // Ride pushes currently carry no kind at all — just the event dict:
      // {"ride_id": ..., "passenger_id": ..., "driver_id": ...}.
      expect(
        NotificationRouter.kindOf({
          'ride_id': 'abc',
          'passenger_id': 'p1',
          'driver_id': 'd1',
        }),
        'ride',
      );
    });

    test('an empty or unusable payload has no kind', () {
      expect(NotificationRouter.kindOf({}), '');
      expect(NotificationRouter.kindOf({'ride_id': ''}), '');
      expect(NotificationRouter.kindOf({'type': '   '}), '');
    });
  });

  group('call detection', () {
    test('an incoming call with a call_id is a call', () {
      expect(
        NotificationRouter.isCall({'event': 'incoming_call', 'call_id': '42'}),
        isTrue,
      );
    });

    test('an incoming call WITHOUT a call_id is not actionable', () {
      // There would be nothing to join, so opening the ringing screen would
      // strand the driver on a dead call.
      expect(NotificationRouter.isCall({'event': 'incoming_call'}), isFalse);
      expect(
        NotificationRouter.isCall({'event': 'incoming_call', 'call_id': ''}),
        isFalse,
      );
    });

    test('a ride push is not a call', () {
      expect(NotificationRouter.isCall({'ride_id': 'abc'}), isFalse);
    });
  });

  group('cold-start hand-off', () {
    test('nothing is pending by default', () {
      NotificationRouter.dispatchPending(); // drain
      expect(NotificationRouter.hasPending, isFalse);
    });

    test('a null launch message leaves nothing pending', () {
      NotificationRouter.holdLaunchMessage(null);
      expect(NotificationRouter.hasPending, isFalse);
    });

    test('dispatching with nothing held is a safe no-op', () {
      expect(NotificationRouter.dispatchPending, returnsNormally);
    });
  });
}
