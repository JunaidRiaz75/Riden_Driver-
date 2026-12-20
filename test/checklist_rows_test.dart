// Checklist rows (gaps contract, Driver app 4): `action_required`, `shared`
// and `vehicle_id` are used when the server sends them; without them the rows
// behave exactly as before.

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Menu/Document/document_checklist.dart';
import 'package:riden_driver_app/models/onboarding_checklist.dart';

Map<String, dynamic> _item([Map<String, dynamic> extra = const {}]) => {
  'key': 'vehicle_insurance',
  'label': 'Insurance',
  'uploaded': true,
  'status': 'approved',
  ...extra,
};

void main() {
  final now = DateTime(2026, 10, 22);

  test('new fields pass through documentRow and the vehicle/driver parsers', () {
    final row = DriverDocumentChecklist.documentRow(
      _item({'action_required': true, 'shared': true, 'vehicle_id': 'veh-1'}),
    );
    expect(row['action_required'], true);
    expect(row['shared'], true);
    expect(row['vehicle_id'], 'veh-1');

    final v = DriverDocumentChecklist.vehicleRows({
      'documents': [_item({'vehicle_id': 'veh-1'})],
    });
    expect(v.single['vehicle_id'], 'veh-1');
    final d = DriverDocumentChecklist.parse({
      'documents': [_item({'shared': true})],
    })!;
    expect(d.documents.single['shared'], true);
  });

  test('absent fields add no keys: rows are exactly as before', () {
    final row = DriverDocumentChecklist.documentRow(_item());
    expect(row.containsKey('action_required'), isFalse);
    expect(row.containsKey('shared'), isFalse);
    expect(row.containsKey('vehicle_id'), isFalse);
  });

  group('OnboardingItem.fromRow', () {
    OnboardingItem item([Map<String, dynamic> extra = const {}]) =>
        OnboardingItem.fromRow(
          DriverDocumentChecklist.documentRow(_item(extra)),
        );

    test('action_required forces a new upload even on an approved document', () {
      expect(item().state(now), DocState.approved);
      final i = item({'action_required': true});
      expect(i.actionRequired, isTrue);
      expect(i.state(now), DocState.needsNewUpload);
    });

    test('shared and vehicle_id are read', () {
      final i = item({'shared': true, 'vehicle_id': 'veh-9'});
      expect(i.shared, isTrue);
      expect(i.vehicleId, 'veh-9');
    });

    test('the sheet\'s own _vehicle_id wins over vehicle_id', () {
      final i = OnboardingItem.fromRow({
        ...DriverDocumentChecklist.documentRow(_item({'vehicle_id': 'veh-9'})),
        '_vehicle_id': 'veh-1',
      });
      expect(i.vehicleId, 'veh-1');
    });

    test('absent: not shared, no vehicle, status decides (fallback)', () {
      final i = item({'status': 'requested', 'uploaded': false});
      expect(i.shared, isFalse);
      expect(i.vehicleId, isNull);
      expect(i.actionRequired, isFalse);
      expect(i.state(now), DocState.needsNewUpload); // via status, as before
    });
  });
}
