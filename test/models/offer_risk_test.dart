import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/offer_risk.dart';

void main() {
  group('OfferRisk.fromJson', () {
    test('challenge with a reason', () {
      final r = OfferRisk.fromJson({
        'risk_action': 'challenge',
        'risk_reason': "Unusual pickup pattern - confirm the passenger's code",
      });
      expect(r.action, RiskAction.challenge);
      expect(r.isChallenge, isTrue);
      expect(r.isFlag, isFalse);
      expect(r.reason, "Unusual pickup pattern - confirm the passenger's code");
    });

    test('flag, allow, block', () {
      expect(OfferRisk.fromJson({'risk_action': 'flag'}).isFlag, isTrue);
      expect(OfferRisk.fromJson({'risk_action': 'allow'}).action, RiskAction.allow);
      expect(OfferRisk.fromJson({'risk_action': 'block'}).action, RiskAction.block);
    });

    test('case and spacing are forgiven', () {
      expect(OfferRisk.fromJson({'risk_action': ' Challenge '}).isChallenge, isTrue);
    });

    test('missing fields: no risk information', () {
      expect(OfferRisk.fromJson({}), OfferRisk.none);
      expect(OfferRisk.fromJson({'risk_reason': 'orphan'}), OfferRisk.none);
      expect(OfferRisk.fromJson(null), OfferRisk.none);
      expect(OfferRisk.fromJson('challenge'), OfferRisk.none);
    });

    test('an unknown action is no risk information', () {
      expect(OfferRisk.fromJson({'risk_action': 'quarantine', 'risk_reason': 'x'}), OfferRisk.none);
      expect(OfferRisk.fromJson({'risk_action': null}), OfferRisk.none);
    });

    test('a blank reason is null', () {
      expect(OfferRisk.fromJson({'risk_action': 'flag', 'risk_reason': '  '}).reason, isNull);
      expect(OfferRisk.fromJson({'risk_action': 'flag', 'risk_reason': 'null'}).reason, isNull);
    });

    test('allow and block change nothing: neither is a challenge or a flag', () {
      for (final a in ['allow', 'block']) {
        final r = OfferRisk.fromJson({'risk_action': a});
        expect(r.isChallenge, isFalse);
        expect(r.isFlag, isFalse);
      }
    });
  });

  group('BookingModel carries the risk', () {
    test('the offer payload with risk fields', () {
      final b = BookingModel.fromJson({
        'id': 'ride-1',
        'risk_action': 'challenge',
        'risk_reason': 'Please confirm',
      });
      expect(b.risk.isChallenge, isTrue);
      expect(b.risk.reason, 'Please confirm');
    });

    test('an older server (no fields) is OfferRisk.none', () {
      expect(BookingModel.fromJson({'id': 'ride-1'}).risk, OfferRisk.none);
    });
  });
}
