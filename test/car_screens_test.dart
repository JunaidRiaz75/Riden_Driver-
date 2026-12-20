// Phase K Item 6: CarPlay / Android Auto screens. The state builder for every
// screen (idle, offer, to pickup, waiting, in ride, trip complete), the car
// actions through the phone's own gates (risk challenge, go-online server
// gate before the vehicle is touched, decline), earnings formatting, and the
// never-the-fare guard (Amendment 3).

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/ride_completion.dart';
import 'package:riden_driver_app/services/car_bridge.dart';
import 'package:riden_driver_app/services/offer_risk_gate.dart';
import 'package:riden_driver_app/utils/app_currency.dart';
import 'package:riden_driver_app/utils/market_currency.dart';

import 'support/fare_scan.dart';

const _id = '66f0c0ffee0000000000abcd';

/// A ride payload full of passenger-money sentinels (see fare_scan.dart),
/// plus what an offer can carry for the driver.
BookingModel _ride(String status, [Map<String, dynamic> extra = const {}]) =>
    BookingModel.fromJson(hostileRide({
      'status': status,
      'pickup_lat': 49.2827,
      'pickup_lng': -123.1207,
      'dropoff_lat': 49.2606,
      'dropoff_lng': -123.2460,
      'driver_offer': {
        'driver_to_pickup_distance_km': 1.8,
        'driver_to_pickup_duration_min': 4,
        'estimated_driver_earning': 18.62,
        'currency': 'CAD',
      },
      ...extra,
    }));

Map<String, dynamic> _state(
  String status, {
  Map<String, dynamic> extra = const {},
  bool online = true,
  RideCompletion? completion,
  int waitingSinceMs = 0,
  String todayEarning = '',
}) =>
    CarBridgeService.carState(
      online: online,
      booking: status.isEmpty ? null : _ride(status, extra),
      status: status,
      completion: completion,
      waitingSinceMs: waitingSinceMs,
      todayEarning: todayEarning,
    );

List<String> _strings(Map<String, dynamic> m) =>
    m.values.whereType<String>().toList();

class _Calls {
  final log = <String>[];
}

CarActions _actions(
  _Calls c, {
  bool emailOk = true,
  bool hasVehicle = true,
  bool approved = true,
  String? dutyNotice,
  BookingModel? booking,
  bool acceptOk = true,
  bool online = true,
  bool challenge = false,
}) =>
    CarActions(
      emailOk: () async {
        c.log.add('email');
        return emailOk;
      },
      hasVehicle: () {
        c.log.add('vehicle');
        return hasVehicle;
      },
      approved: () async {
        c.log.add('approved');
        return approved;
      },
      openDuty: () async {
        c.log.add('duty');
        return dutyNotice;
      },
      markOnline: () async => c.log.add('online'),
      currentBooking: () => booking,
      accept: (id) async {
        c.log.add('accept:$id');
        return acceptOk;
      },
      decline: (id) async => c.log.add('decline:$id'),
      isOnline: () => online,
      resumePolling: () => c.log.add('poll'),
      needsRiskChallenge: (_) => challenge,
      stopRequestSound: () => c.log.add('silence'),
      onAccepted: (b) => c.log.add('phone:accepted'),
      onDeclined: (id) => c.log.add('phone:declined'),
    );

void main() {
  tearDown(() {
    ArsbUiFlags.resetForTests();
    OfferRiskGate.verified.clear();
  });

  group('car state per screen', () {
    test('idle offline: Go Online, today, the refusal notice', () {
      final s = CarBridgeService.carState(
        online: false,
        booking: null,
        status: '',
        notice: "Can't go online: vehicle not active",
        todayEarning: r'C$45.20',
      );
      expect(s['phase'], 'idle');
      expect(s['online'], isFalse);
      expect(s['todayEarning'], r'C$45.20');
      expect(s['notice'], "Can't go online: vehicle not active");
      expect(s['hasRequest'], isFalse);
      expect(s['hasActive'], isFalse);
      expect(s['primaryAction'], '');
    });

    test('idle online: no notice, today still there', () {
      final s = _state('', todayEarning: r'C$45.20');
      expect(s['phase'], 'idle');
      expect(s['online'], isTrue);
      expect(s['notice'], '');
      expect(s['todayEarning'], r'C$45.20');
    });

    test('offer: net estimate, first name, rating, pickup distance + ETA', () {
      final s = _state('requested', extra: {
        'passenger': {'name': 'Riley Chen', 'rating': 4.87},
      });
      expect(s['phase'], 'offer');
      expect(s['hasRequest'], isTrue);
      expect(s['earning'], r'C$18.62');
      expect(s['passengerName'], 'Riley');
      expect(s['passengerRating'], '4.9');
      expect(s['pickupDistance'], '1.8 km');
      expect(s['pickupEta'], isNotEmpty);
      expect(s['requestPhoneCheck'], isFalse);
      expect(s['todayEarning'], '', reason: 'idle-only');
      expect(s['primaryAction'], '');
    });

    test('offer without a passenger block: no placeholder name, no rating', () {
      final s = _state('requested');
      expect(s['passengerName'], '');
      expect(s['passengerRating'], '');
    });

    test('offer without an estimate: a dash, never the fare', () {
      final s = _state('requested', extra: {'driver_offer': null});
      expect(s['earning'], '—');
      expect(s['pickupEta'], '');
      expectNoPassengerFare(_strings(s), where: 'offer, no estimate');
    });

    test('a challenged offer needs the phone until it is verified there', () {
      final extra = {'risk_action': 'challenge'};
      expect(_state('requested', extra: extra)['requestPhoneCheck'], isFalse,
          reason: 'flag off: no challenge anywhere');
      ArsbUiFlags.riskChallenge = true;
      expect(_state('requested', extra: extra)['requestPhoneCheck'], isTrue);
      OfferRiskGate.verified.add(_id);
      expect(_state('requested', extra: extra)['requestPhoneCheck'], isFalse);
    });

    test('to pickup: pickup address, Arrived, Navigate', () {
      final s = _state('driver_assigned');
      expect(s['phase'], 'to_pickup');
      expect(s['address'], '1 Main St');
      expect(s['addressLabel'], 'Pickup');
      expect(s['primaryAction'], 'Arrived');
      expect(s['canNavigate'], isTrue);
      expect(s['earning'], r'C$18.62');
      expect(s['waitingSinceMs'], 0);
    });

    test('waiting: Start Ride + the timer origin, no Navigate', () {
      final s = _state('driver_arrived', waitingSinceMs: 1700000000000);
      expect(s['phase'], 'waiting');
      expect(s['primaryAction'], 'Start Ride');
      expect(s['waitingSinceMs'], 1700000000000);
      expect(s['canNavigate'], isFalse);
      expect(s['address'], '1 Main St');
    });

    test('in ride: drop-off address, Complete Ride, Navigate', () {
      final s = _state('started', waitingSinceMs: 1700000000000);
      expect(s['phase'], 'in_ride');
      expect(s['address'], '2 Side St');
      expect(s['addressLabel'], 'Drop-off');
      expect(s['primaryAction'], 'Complete Ride');
      expect(s['canNavigate'], isTrue);
      expect(s['waitingSinceMs'], 0, reason: 'the timer is waiting-only');
    });

    test('trip complete: net + tip only, until Done', () {
      const c = RideCompletion(rideId: _id, net: 15.25, tip: 2, currency: 'CAD');
      final s = _state('', completion: c);
      expect(s['phase'], 'complete');
      expect(s['completedNet'], r'C$15.25');
      expect(s['completedTip'], r'C$2.00');
      expect(s['hasActive'], isFalse);
      expect(s['todayEarning'], '');
      // Done clears the completion: idle again.
      expect(_state('')['phase'], 'idle');
    });

    test('trip complete without a tip: no tip line', () {
      const c = RideCompletion(rideId: _id, net: 15.25, tip: 0, currency: 'CAD');
      expect(_state('', completion: c)['completedTip'], '');
    });

    test('a new offer replaces the summary; a live ride beats it too', () {
      const c = RideCompletion(rideId: 'old', net: 15.25);
      expect(_state('requested', completion: c)['phase'], 'offer');
      expect(_state('started', completion: c)['phase'], 'in_ride');
      expect(_state('requested', completion: c)['completedNet'], '');
      // A finished ride still current (poll lag) shows the summary.
      expect(_state('completed', completion: c)['phase'], 'complete');
    });

    test('every phase key the native screens switch on', () {
      expect(carPhaseKeys.values.toSet(), {
        'idle', 'offer', 'to_pickup', 'waiting', 'in_ride', 'complete',
      });
      expect(CarBridgeService.phaseFor(null, ''), CarPhase.idle);
      expect(CarBridgeService.phaseFor(_ride('accepted'), 'accepted'),
          CarPhase.toPickup);
      expect(CarBridgeService.phaseFor(_ride('arrived'), 'arrived'),
          CarPhase.waiting);
      expect(CarBridgeService.phaseFor(_ride('ongoing'), 'ongoing'),
          CarPhase.inRide);
      expect(CarBridgeService.phaseFor(_ride('cancelled'), 'cancelled'),
          CarPhase.idle);
    });
  });

  group('never the passenger fare (Amendment 3)', () {
    test('no screen carries a fare label or amount', () {
      final c = RideCompletion.fromBody(_id, hostileRide({
        'driver_earning': 15.25,
        'tip': 2.0,
      }))!;
      for (final st in [
        '', 'requested', 'driver_assigned', 'driver_arrived', 'started',
        'completed', 'cancelled',
      ]) {
        final s = _state(st, completion: c, waitingSinceMs: 1, todayEarning: r'C$45.20');
        expectNoPassengerFare(_strings(s), where: 'car "$st"');
      }
    });

    test('the summary reads driver_earning + tip, nothing else', () {
      final c = RideCompletion.fromBody(_id, hostileRide({
        'driver_earning': 15.25,
        'tip_amount': '2.5',
      }))!;
      expect(c.net, 15.25);
      expect(c.tip, 2.5);
      expect(c.tolls, isNull);
      expect(RideCompletion.fromBody(_id, {'driver_earning': 9, 'tolls': 1.75})!.tolls,
          1.75);
      // No driver_earning (older server): no money screen, never a fare.
      expect(RideCompletion.fromBody(_id, hostileRide({})), isNull);
      expect(RideCompletion.fromBody(_id, null), isNull);
    });
  });

  group('earnings formatting', () {
    test('two decimals with the API symbol', () {
      expect(CarBridgeService.carMoney(12.5, symbol: r'C$'), r'C$12.50');
      expect(CarBridgeService.carMoney(0, symbol: r'$'), r'$0.00');
      expect(CarBridgeService.carMoney(1234.567, symbol: 'Rs '), 'Rs 1234.57');
    });

    test('no symbol from the server: the market symbol, never bare', () {
      MarketCurrency.setForTest('CAD');
      addTearDown(() => MarketCurrency.setForTest(null));
      expect(CarBridgeService.carMoney(9.1), r'C$9.10');
      MarketCurrency.setForTest(null);
      expect(CarBridgeService.carMoney(9.1), '${AppCurrency.symbol}9.10');
    });

    test('summary currency follows the response', () {
      const usd = RideCompletion(rideId: _id, net: 10, tip: 1.5, currency: 'USD');
      final s = _state('', completion: usd);
      expect(s['completedNet'], r'$10.00');
      expect(s['completedTip'], r'$1.50');
    });
  });

  group('car Go Online: the server gate first', () {
    test('success: the phone\'s order — vehicle → approval → email → duty '
        '→ online; the vehicle\'s active flag is never touched', () async {
      final c = _Calls();
      final a = _actions(c);
      expect(await a.goOnline(), CarActionResult.done);
      expect(c.log, ['vehicle', 'approved', 'email', 'duty', 'online']);
      expect(a.offlineNotice, '');
    });

    test('refused by the server: stays offline', () async {
      final c = _Calls();
      final a = _actions(c, dutyNotice: "Can't go online: vehicle not active");
      expect(await a.goOnline(), CarActionResult.refused);
      expect(c.log, ['vehicle', 'approved', 'email', 'duty']);
      expect(a.offlineNotice, "Can't go online: vehicle not active");
    });

    test('verification pending: stops before email and the server', () async {
      final c = _Calls();
      final a = _actions(c, approved: false);
      expect(await a.goOnline(), CarActionResult.refused);
      expect(c.log, ['vehicle', 'approved']);
      expect(a.offlineNotice, CarActions.verificationPendingNotice);
    });

    test('a photo check refusal is a notice only (the selfie is phone-only)',
        () async {
      final c = _Calls();
      final a = _actions(c,
          dutyNotice: "Can't go online: take a quick selfie on your phone");
      expect(await a.goOnline(), CarActionResult.refused);
      expect(a.offlineNotice, contains('on your phone'));
      expect(c.log, isNot(contains('online')));
    });

    test('unverified email: stops before the server', () async {
      final c = _Calls();
      final a = _actions(c, emailOk: false);
      expect(await a.goOnline(), CarActionResult.refused);
      expect(c.log, ['vehicle', 'approved', 'email']);
      expect(a.offlineNotice, CarActions.verifyEmailNotice);
    });

    test('no vehicle: the phone guard, before the server', () async {
      final c = _Calls();
      final a = _actions(c, hasVehicle: false);
      expect(await a.goOnline(), CarActionResult.refused);
      expect(c.log, ['vehicle']);
      expect(a.offlineNotice, CarActions.addVehicleNotice);
    });
  });

  group('car Accept: the phone accept path', () {
    test('a challenged offer is never accepted from the car', () async {
      final c = _Calls();
      final a = _actions(c, booking: _ride('requested'), challenge: true);
      expect(await a.acceptOffer(), CarActionResult.checkPhone);
      expect(c.log.where((e) => e.startsWith('accept')), isEmpty);
      expect(a.actionNotice, 'Check your phone to accept');
    });

    test('the real gate: flag on + challenge + not verified → no accept',
        () async {
      ArsbUiFlags.riskChallenge = true;
      final c = _Calls();
      final offer = _ride('requested', {'risk_action': 'challenge'});
      final a = CarActions(
        emailOk: () async => true,
        hasVehicle: () => true,
        approved: () async => true,
        openDuty: () async => null,
        markOnline: () async {},
        currentBooking: () => offer,
        accept: (id) async {
          c.log.add('accept:$id');
          return true;
        },
        decline: (_) async {},
        isOnline: () => true,
        resumePolling: () {},
      );
      expect(await a.acceptOffer(), CarActionResult.checkPhone);
      expect(c.log, isEmpty);
      // Passed on the phone: the same Accept now goes through.
      OfferRiskGate.verified.add(_id);
      expect(await a.acceptOffer(), CarActionResult.done);
      expect(c.log, ['accept:$_id']);
    });

    test('no challenge: the phone accept call, then the phone follows', () async {
      final c = _Calls();
      final a = _actions(c, booking: _ride('requested'));
      expect(await a.acceptOffer(), CarActionResult.done);
      expect(c.log, ['silence', 'accept:$_id', 'phone:accepted']);
      expect(a.actionNotice, '');
    });

    test('accept refused: a notice, back to polling', () async {
      final c = _Calls();
      final a = _actions(c, booking: _ride('requested'), acceptOk: false);
      expect(await a.acceptOffer(), CarActionResult.refused);
      expect(c.log, ['silence', 'accept:$_id', 'poll']);
      expect(a.actionNotice, CarActions.offerGoneNotice);
    });

    test('nothing to accept: an active ride or no ride', () async {
      final c = _Calls();
      expect(await _actions(c).acceptOffer(), CarActionResult.ignored);
      expect(await _actions(c, booking: _ride('started')).acceptOffer(),
          CarActionResult.ignored);
      expect(c.log, isEmpty);
    });
  });

  group('car Decline: the phone decline path', () {
    test('declines the offer, the phone follows, polling resumes', () async {
      final c = _Calls();
      final a = _actions(c, booking: _ride('requested'));
      expect(await a.declineOffer(), CarActionResult.done);
      expect(c.log, ['silence', 'decline:$_id', 'phone:declined', 'poll']);
    });

    test('a challenged offer can still be declined from the car', () async {
      final c = _Calls();
      final a = _actions(c, booking: _ride('requested'), challenge: true);
      expect(await a.declineOffer(), CarActionResult.done);
      expect(c.log, contains('decline:$_id'));
    });

    test('offline: no polling restart; no offer: nothing', () async {
      final c = _Calls();
      await _actions(c, booking: _ride('requested'), online: false)
          .declineOffer();
      expect(c.log, isNot(contains('poll')));
      final c2 = _Calls();
      expect(await _actions(c2, booking: _ride('driver_assigned')).declineOffer(),
          CarActionResult.ignored);
      expect(c2.log, isEmpty);
    });
  });

  group('Navigate hand-off target', () {
    test('pickup before the trip, drop-off after, nothing otherwise', () {
      final toPickup = CarBridgeService.navTargetFor(
          _ride('driver_assigned'), 'driver_assigned')!;
      expect(toPickup['lat'], 49.2827);
      expect(toPickup['label'], 'pickup');
      final inRide = CarBridgeService.navTargetFor(_ride('started'), 'started')!;
      expect(inRide['lng'], -123.2460);
      expect(inRide['label'], 'drop-off');
      expect(CarBridgeService.navTargetFor(_ride('requested'), 'requested'),
          isNull);
    });

    test('the phone\'s tracked target (curb point, next stop) wins', () {
      final t = CarBridgeService.navTargetFor(_ride('started'), 'started',
          tracked: (49.27, -123.1, 'next stop'))!;
      expect(t, {'lat': 49.27, 'lng': -123.1, 'label': 'next stop'});
    });

    test('no coordinates: no target', () {
      final b = _ride('driver_assigned', {'pickup_lat': 0, 'pickup_lng': 0});
      expect(CarBridgeService.navTargetFor(b, 'driver_assigned'), isNull);
    });
  });
}
