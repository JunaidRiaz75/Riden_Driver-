import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Menu/Document/document_checklist.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

Map<String, dynamic> item(
  String key, {
  String source = 'standard',
  bool uploaded = false,
  String? status,
  String? reason,
  String? expiry,
}) =>
    {
      'key': key,
      'label': key.toUpperCase(),
      'description': 'about $key',
      'source': source,
      'uploaded': uploaded,
      'status': status,
      'rejection_reason': reason,
      'expiry_date': expiry,
    };

void main() {
  group('DriverDocumentChecklist.parse', () {
    test('renders the server checklist with no local market id', () {
      final c = DriverDocumentChecklist.parse({
        'completed': 1,
        'total': 2,
        'verification_completed': false,
        'market_assigned': true,
        'documents': [
          item('licence', uploaded: true, status: 'rejected', reason: 'blurry'),
          item('abstract', expiry: '2027-03-14T23:59:59'),
        ],
      })!;
      expect(c.marketAssigned, isTrue);
      expect(c.documents.map((d) => d['key']), ['licence', 'abstract']);
      final licence = c.documents.first;
      expect(licence['label'], 'LICENCE');
      expect(licence['description'], 'about licence');
      expect(licence['uploaded'], isTrue);
      expect(licence['status'], 'rejected');
      expect(licence['rejection_reason'], 'blurry');
      expect(c.documents[1]['expires_at'], '2027-03-14T23:59:59');
    });

    test('keeps the first row when a request repeats a standard key', () {
      final c = DriverDocumentChecklist.parse({
        'market_assigned': true,
        'documents': [
          item('licence', uploaded: true, status: 'approved'),
          item('licence', source: 'requested'),
          item('permit', source: 'requested'),
        ],
      })!;
      expect(c.documents.map((d) => d['key']), ['licence', 'permit']);
      expect(c.documents.first['source'], 'standard');
      expect(c.documents.first['status'], 'approved');
    });

    test('reports an account with no market', () {
      final c = DriverDocumentChecklist.parse(
          {'market_assigned': false, 'documents': <Object>[]})!;
      expect(c.marketAssigned, isFalse);
      expect(c.documents, isEmpty);
    });

    test('a body that is not a checklist is null', () {
      expect(DriverDocumentChecklist.parse(null), isNull);
      expect(DriverDocumentChecklist.parse(<Object>[]), isNull);
      expect(DriverDocumentChecklist.parse({'detail': 'nope'}), isNull);
    });

    test('falls back to the key when a label is empty', () {
      final c = DriverDocumentChecklist.parse({
        'documents': [
          {'key': 'permit', 'label': ''},
          {'label': 'no key'},
        ],
      })!;
      expect(c.documents.single['label'], 'permit');
      // No flag from an older server: a non-empty list implies a market.
      expect(c.marketAssigned, isTrue);
    });
  });

  group('DriverDocumentChecklist.withRequests', () {
    final rows = DriverDocumentChecklist.parse({
      'market_assigned': true,
      'documents': [item('licence', uploaded: true, status: 'approved')],
    })!
        .documents;

    test('an open request for a listed document asks for a re-upload', () {
      final out = DriverDocumentChecklist.withRequests(rows, [
        {'key': 'licence', 'label': 'Licence', 'note': 'Expired', 'fulfilled': false},
      ]);
      expect(out, hasLength(1));
      expect(out.single['status'], 'requested');
      expect(out.single['uploaded'], isFalse);
      expect(out.single['rejection_reason'], 'Expired');
    });

    test('a request without a note gets the default ask', () {
      final out = DriverDocumentChecklist.withRequests(rows, [
        {'key': 'licence', 'fulfilled': false},
      ]);
      expect(out.single['rejection_reason'], 'Please upload this document again.');
    });

    test('a request for a new document adds a row; fulfilled ones are ignored', () {
      final out = DriverDocumentChecklist.withRequests(rows, [
        {'key': 'permit', 'label': 'City permit', 'note': 'Needed', 'fulfilled': false},
        {'key': 'licence', 'note': 'old', 'fulfilled': true},
      ]);
      expect(out.map((d) => d['key']), ['licence', 'permit']);
      expect(out.first['status'], 'approved');
      expect(out[1]['label'], 'City permit');
      expect(out[1]['uploaded'], isFalse);
    });

    test('an unreadable inbox leaves the rows alone', () {
      expect(DriverDocumentChecklist.withRequests(rows, {'detail': 'x'}), rows);
    });
  });

  test('vehicleRows reads a vehicle checklist without a market id', () {
    final out = DriverDocumentChecklist.vehicleRows({
      'vehicle': {'id': 'v1'},
      'market_assigned': true,
      'market_id': 'm1',
      'documents': [
        {
          'key': 'registration',
          'label': 'Registration',
          'description': null,
          'is_image': false,
          'uploaded': true,
          'status': 'pending',
          'rejection_reason': null,
          'expiry_date': null,
        },
      ],
    });
    expect(out.single['key'], 'registration');
    expect(out.single['description'], '');
    expect(out.single['status'], 'pending');
    expect(DriverDocumentChecklist.vehicleRows(null), isEmpty);
  });

  group('AuthController.profileMarketId', () {
    test('reads market_id from /users/me', () {
      expect(AuthController.profileMarketId({'market_id': 'abc123'}), 'abc123');
    });

    test('null when the server does not send one', () {
      expect(AuthController.profileMarketId({'id': 'u1'}), isNull);
      expect(AuthController.profileMarketId({'market_id': null}), isNull);
      expect(AuthController.profileMarketId({'market_id': ' '}), isNull);
    });
  });
}
