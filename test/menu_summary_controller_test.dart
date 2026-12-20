import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/controllers/menu_summary_controller.dart';

/// A fake API for MenuSummaryController: one canned response per endpoint,
/// matched on the URL path. A value that is a Map is a 200 JSON object, null is
/// a failed / unusable response, and an Exception is thrown (a network error).
class FakeApi {
  final Map<String, Object?> responses = {};
  final List<Uri> calls = [];

  FakeApi([Map<String, Object?>? initial]) {
    if (initial != null) responses.addAll(initial);
  }

  int callsTo(String pathSuffix) =>
      calls.where((u) => u.path.endsWith(pathSuffix)).length;

  Future<Map<String, dynamic>?> call(Uri url) async {
    calls.add(url);
    final key = responses.keys.firstWhere(
      (suffix) => url.path.endsWith(suffix),
      orElse: () => throw StateError('unexpected request to $url'),
    );
    final value = responses[key];
    if (value is Exception) throw value;
    return value as Map<String, dynamic>?;
  }
}

const _activities = '/driver-rides/activities';
const _bank = '/drivers/bank-details';
const _documents = '/drivers/documents/checklist';
const _account = '/users/me';
const _complaints = '/driver/complaints';
const _activation = '/drivers/me/activation-status';

/// Every endpoint answers, but none has anything to show.
Map<String, Object?> quietResponses() => {
      _activities: {'total': 0},
      _bank: {'has_bank_details': true},
      _documents: {'documents': <Object>[]},
      _account: {'is_email_verified': true},
      _complaints: {'items': <Object>[]},
    };

/// Runs one refresh with [overrides] on top of [quietResponses].
Future<MenuSummaryController> refreshed(Map<String, Object?> overrides) async {
  final api = FakeApi({...quietResponses(), ...overrides});
  final c = MenuSummaryController(fetchJson: api.call);
  await c.refreshAll();
  return c;
}

Map<String, dynamic> doc(String status, {bool uploaded = true}) =>
    {'status': status, 'uploaded': uploaded};

void main() {
  group('activities', () {
    test('shows the completed-trip total and asks for completed rides', () async {
      final api = FakeApi({...quietResponses(), _activities: {'total': 12}});
      final c = MenuSummaryController(fetchJson: api.call);
      await c.refreshAll();

      expect(c.activities.value?.text, '12 completed trips');
      expect(c.activities.value?.attention, isFalse);
      final call = api.calls.firstWhere((u) => u.path.endsWith(_activities));
      expect(call.queryParameters['filter'], 'completed');
    });

    test('uses the singular for one trip', () async {
      final c = await refreshed({_activities: {'total': 1}});
      expect(c.activities.value?.text, '1 completed trip');
    });

    test('shows nothing for zero or an unusable total', () async {
      expect((await refreshed({_activities: {'total': 0}})).activities.value, isNull);
      expect((await refreshed({_activities: {'total': '12'}})).activities.value, isNull);
      expect((await refreshed({_activities: <String, dynamic>{}})).activities.value, isNull);
    });
  });

  group('payments (bank details)', () {
    test('has_bank_details true is a plain line', () async {
      final c = await refreshed({_bank: {'has_bank_details': true}});
      expect(c.payments.value?.text, 'Bank details added');
      expect(c.payments.value?.attention, isFalse);
    });

    test('has_bank_details false asks the driver to act', () async {
      final c = await refreshed({_bank: {'has_bank_details': false}});
      expect(c.payments.value?.text, 'Add bank details');
      expect(c.payments.value?.attention, isTrue);
    });

    test('a missing or non-bool flag shows nothing', () async {
      expect((await refreshed({_bank: <String, dynamic>{}})).payments.value, isNull);
      expect((await refreshed({_bank: {'has_bank_details': 'yes'}})).payments.value, isNull);
    });
  });

  group('documents', () {
    test('counts rejected and missing documents as needing attention', () async {
      final c = await refreshed({
        _documents: {
          'documents': [
            doc('rejected'),
            doc('not_uploaded', uploaded: false),
            doc('approved'),
          ],
          'verification_completed': false,
        },
      });
      expect(c.documents.value?.text, '2 need attention');
      expect(c.documents.value?.attention, isTrue);
    });

    test('documents Riden marked as not needed (exempt) are never counted',
        () async {
      final c = await refreshed({
        _documents: {
          'documents': [
            {...doc('not_uploaded', uploaded: false), 'exempt': true},
            {...doc('rejected'), 'exempt': true},
            doc('not_uploaded', uploaded: false),
          ],
        },
      });
      expect(c.documents.value?.text, '1 need attention');
    });

    test('attention wins over an in-review document', () async {
      final c = await refreshed({
        _documents: {
          'documents': [doc('rejected'), doc('pending')],
        },
      });
      expect(c.documents.value?.text, '1 need attention');
      expect(c.documents.value?.attention, isTrue);
    });

    // K0-1: documents approved is not "approved to drive". "All approved"
    // needs the server's activation (GET /drivers/me/activation-status).
    test('says All approved once documents are done AND the driver is activated',
        () async {
      final c = await refreshed({
        _documents: {
          'documents': [doc('approved'), doc('approved')],
          'verification_completed': true,
        },
        _activation: {'can_go_online': true},
      });
      expect(c.documents.value?.text, 'All approved');
      expect(c.documents.value?.attention, isFalse);
    });

    test('documents done but not activated: never "All approved"', () async {
      for (final activation in <Object?>[
        {'can_go_online': false, 'verification_status': 'under_review'},
        null, // 404 on an older server / failed request
        Exception('offline'),
      ]) {
        final c = await refreshed({
          _documents: {
            'documents': [doc('approved'), doc('approved')],
            'verification_completed': true,
          },
          _activation: activation,
        });
        expect(c.documents.value?.text, 'Documents approved · activation pending',
            reason: '$activation');
        expect(c.documents.value?.attention, isFalse);
      }
    });

    test('the activation status is only asked for once documents are done',
        () async {
      final api = FakeApi({
        ...quietResponses(),
        _documents: {
          'documents': [doc('approved'), doc('pending')],
          'verification_completed': false,
        },
      });
      await MenuSummaryController(fetchJson: api.call).refreshAll();
      expect(api.callsTo(_activation), 0);
    });

    test('says In review when uploads are waiting on the admin', () async {
      final c = await refreshed({
        _documents: {
          'documents': [doc('approved'), doc('pending')],
          'verification_completed': false,
        },
      });
      expect(c.documents.value?.text, 'In review');
      expect(c.documents.value?.attention, isFalse);
    });

    test('an empty checklist shows nothing', () async {
      final c = await refreshed({_documents: {'documents': <Object>[]}});
      expect(c.documents.value, isNull);
    });

    test('a driver with no market yet shows nothing', () async {
      final c = await refreshed({
        _documents: {
          'market_assigned': false,
          'documents': [doc('rejected'), doc('not_uploaded', uploaded: false)],
        },
      });
      expect(c.documents.value, isNull);
    });
  });

  group('account', () {
    test('an unverified email needs attention', () async {
      final c = await refreshed({_account: {'is_email_verified': false}});
      expect(c.account.value?.text, 'Verify your email');
      expect(c.account.value?.attention, isTrue);
    });

    test('a verified or unknown email shows nothing', () async {
      expect((await refreshed({_account: {'is_email_verified': true}})).account.value, isNull);
      expect((await refreshed({_account: <String, dynamic>{}})).account.value, isNull);
    });
  });

  group('complaints', () {
    test('counts only open complaints', () async {
      final c = await refreshed({
        _complaints: {
          'items': [
            {'status': 'pending'},
            {'status': 'in_progress'},
            {'status': 'resolved'},
            {'status': 'closed'},
          ],
        },
      });
      expect(c.complaints.value?.text, '2 open');
      expect(c.complaints.value?.attention, isTrue);
    });

    test('no open complaints shows nothing', () async {
      final c = await refreshed({
        _complaints: {
          'items': [
            {'status': 'resolved'},
          ],
        },
      });
      expect(c.complaints.value, isNull);
    });

    test('an unusable body shows nothing', () async {
      final c = await refreshed({_complaints: {'items': 'oops'}});
      expect(c.complaints.value, isNull);
    });
  });

  group('failures', () {
    test('a failed request leaves that line empty and keeps the others',
        () async {
      final c = await refreshed({
        _activities: {'total': 5},
        _bank: null, // non-200 / unparseable
      });
      expect(c.activities.value?.text, '5 completed trips');
      expect(c.payments.value, isNull);
    });

    test('a thrown error clears the line and never escapes refreshAll', () async {
      final api = FakeApi({
        ...quietResponses(),
        _activities: {'total': 3},
        _complaints: Exception('socket closed'),
      });
      final c = MenuSummaryController(fetchJson: api.call);
      await expectLater(c.refreshAll(), completes);
      expect(c.activities.value?.text, '3 completed trips');
      expect(c.complaints.value, isNull);
    });

    test('a failure drops the previous value instead of keeping it', () async {
      final api = FakeApi({
        ...quietResponses(),
        _activities: {'total': 5},
        _account: Exception('boom'), // keeps the round retryable
      });
      final c = MenuSummaryController(fetchJson: api.call);
      await c.refreshAll();
      expect(c.activities.value?.text, '5 completed trips');

      api.responses[_activities] = null;
      await c.refreshAll();
      expect(c.activities.value, isNull);
    });

    test('a failed round is retried on the next call, not held by the TTL',
        () async {
      final api = FakeApi({
        ...quietResponses(),
        _account: Exception('boom'),
      });
      final c = MenuSummaryController(fetchJson: api.call);
      await c.refreshAll();
      expect(api.callsTo(_account), 1);

      api.responses[_account] = {'is_email_verified': false};
      await c.refreshAll();
      expect(api.callsTo(_account), 2);
      expect(c.account.value?.text, 'Verify your email');
    });
  });

  group('refresh scheduling', () {
    test('a successful round is reused within the TTL', () async {
      final api = FakeApi(quietResponses());
      final c = MenuSummaryController(fetchJson: api.call);
      await c.refreshAll();
      expect(api.calls, hasLength(5));

      await c.refreshAll();
      expect(api.calls, hasLength(5));
    });

    test('invalidate() lets the next refresh run before the TTL is up', () async {
      final api = FakeApi(quietResponses());
      final c = MenuSummaryController(fetchJson: api.call);
      await c.refreshAll();
      c.invalidate();
      await c.refreshAll();
      expect(api.calls, hasLength(10));
    });

    test('overlapping calls share one round of requests', () async {
      final api = FakeApi(quietResponses());
      final c = MenuSummaryController(fetchJson: api.call);
      await Future.wait([c.refreshAll(), c.refreshAll(), c.refreshAll()]);
      expect(api.calls, hasLength(5));
    });
  });

  group('reset', () {
    test('clears every line', () async {
      final c = await refreshed({
        _activities: {'total': 4},
        _bank: {'has_bank_details': false},
        _documents: {
          'documents': [doc('rejected')],
        },
        _account: {'is_email_verified': false},
        _complaints: {
          'items': [
            {'status': 'pending'},
          ],
        },
      });
      for (final line in [
        c.activities,
        c.payments,
        c.documents,
        c.account,
        c.complaints,
      ]) {
        expect(line.value, isNotNull);
      }

      c.reset();

      for (final line in [
        c.activities,
        c.payments,
        c.documents,
        c.account,
        c.complaints,
      ]) {
        expect(line.value, isNull);
      }
    });

    test('lets the next refresh fetch again instead of waiting out the TTL',
        () async {
      final api = FakeApi({...quietResponses(), _activities: {'total': 2}});
      final c = MenuSummaryController(fetchJson: api.call);
      await c.refreshAll();
      expect(api.calls, hasLength(5));

      c.reset();
      api.responses[_activities] = {'total': 9};
      await c.refreshAll();
      expect(api.calls, hasLength(10));
      expect(c.activities.value?.text, '9 completed trips');
    });

    test('drops a response that lands after the driver changed', () async {
      final gate = Completer<Map<String, dynamic>?>();
      final api = FakeApi(quietResponses());
      final c = MenuSummaryController(fetchJson: (url) {
        if (url.path.endsWith(_activities)) {
          api.calls.add(url);
          return gate.future;
        }
        return api.call(url);
      });

      final round = c.refreshAll();
      await pumpEventQueue();
      c.reset(); // logout / different driver signs in
      gate.complete({'total': 99});
      await round;

      expect(c.activities.value, isNull, reason: "previous driver's value");

      // The abandoned round must not block the new driver's refresh.
      await c.refreshAll();
      expect(api.calls.where((u) => u.path.endsWith(_bank)), hasLength(2));
    });
  });
}
