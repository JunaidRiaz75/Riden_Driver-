import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/document_expiry_banner_controller.dart';
import 'package:riden_driver_app/models/driver_document_status.dart';
import 'package:riden_driver_app/services/arsb_store.dart';
import 'package:riden_driver_app/services/document_status_repository.dart';

import '../support/fake_periodic.dart';

class _Repo implements DocumentStatusRepository {
  _Repo(this.rows);
  List<DriverDocumentStatus>? rows;
  int calls = 0;

  @override
  Future<List<DriverDocumentStatus>?> fetch({required DateTime now}) async {
    calls++;
    return rows?.map((s) => s.withDaysFrom(now)).toList();
  }
}

DriverDocumentStatus _doc(String type, DateTime today, int daysAhead, {String? vehicleId}) {
  final day = DateTime(today.year, today.month, today.day + daysAhead, 23, 59, 59);
  return DriverDocumentStatus.tryParse(
    {'key': type, 'label': type.toUpperCase(), 'expiry_date': day.toIso8601String()},
    now: today,
    vehicleId: vehicleId,
  )!;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryArsbStore store;
  late DateTime now;
  late FakePeriodicFactory periodic;
  late String owner;

  setUp(() {
    store = MemoryArsbStore();
    now = DateTime(2026, 10, 4, 9);
    periodic = FakePeriodicFactory();
    owner = 'driver-1';
  });
  tearDown(Get.reset);

  DocumentExpiryBannerController make(_Repo repo) => Get.put(
    DocumentExpiryBannerController(
      repository: repo,
      store: store,
      clock: () => now,
      ownerId: () => owner,
      periodic: periodic.call,
    ),
  );

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('reads on creation, shows the most urgent two, remembers the check', () async {
    final repo = _Repo([
      _doc('far', now, 90),
      _doc('b', now, 20),
      _doc('c', now, 3),
      _doc('d', now, 12),
    ]);
    final c = make(repo);
    await settle();
    expect(repo.calls, 1);
    expect(c.banners.map((s) => s.type), ['c', 'd']);
    expect(store.read<int>(DocumentExpiryBannerController.lastCheckedKey), now.millisecondsSinceEpoch);
    expect(store.read<List>(DocumentExpiryBannerController.cacheKey), hasLength(4));
  });

  test('nothing due: no banners and no fuss', () async {
    final c = make(_Repo([_doc('far', now, 90)]));
    await settle();
    expect(c.banners, isEmpty);
  });

  test('a read within 24 h is not repeated, and the cache feeds the banners', () async {
    final first = _Repo([_doc('c', now, 3)]);
    make(first);
    await settle();
    Get.delete<DocumentExpiryBannerController>();

    now = now.add(const Duration(hours: 5)); // later the same day
    final second = _Repo([]);
    final c = make(second);
    await settle();
    expect(second.calls, 0);
    expect(c.banners.single.type, 'c');
    expect(c.banners.single.daysRemaining, 3);
  });

  test('days left are recounted from the date when the cache is reused', () async {
    make(_Repo([_doc('c', now, 10)]));
    await settle();
    Get.delete<DocumentExpiryBannerController>();

    now = now.add(const Duration(hours: 23)); // next calendar day
    final c = make(_Repo([]));
    await settle();
    expect(c.banners.single.daysRemaining, 9);
  });

  test('after 24 h the next start reads again', () async {
    make(_Repo([_doc('c', now, 3)]));
    await settle();
    Get.delete<DocumentExpiryBannerController>();

    now = now.add(const Duration(hours: 24, minutes: 1));
    final second = _Repo([_doc('x', now, 2)]);
    final c = make(second);
    await settle();
    expect(second.calls, 1);
    expect(c.banners.single.type, 'x');
  });

  test('a 24-hour periodic timer re-reads', () async {
    final repo = _Repo([_doc('c', now, 3)]);
    make(repo);
    await settle();
    expect(periodic.created.single.period, const Duration(hours: 24));
    now = now.add(const Duration(hours: 24));
    repo.rows = [_doc('c', now, 3), _doc('new', now, 1)];
    periodic.last.fire();
    await settle();
    expect(repo.calls, 2);
    expect(Get.find<DocumentExpiryBannerController>().banners.map((s) => s.type), ['new', 'c']);
  });

  test('closing cancels the timer', () async {
    make(_Repo([]));
    await settle();
    Get.delete<DocumentExpiryBannerController>();
    expect(periodic.last.cancelled, isTrue);
  });

  test('a failed read keeps what was remembered and is not hammered', () async {
    final repo = _Repo([_doc('c', now, 3)]);
    final c = make(repo);
    await settle();
    expect(repo.calls, 1);

    now = now.add(const Duration(hours: 25));
    repo.rows = null; // the network is down
    await c.check();
    expect(repo.calls, 2);
    expect(c.banners.single.type, 'c'); // still shown

    await c.checkIfDue(); // within 15 minutes of the failure
    expect(repo.calls, 2);
    now = now.add(const Duration(minutes: 16));
    await c.checkIfDue();
    expect(repo.calls, 3);
  });

  test('returning to the foreground re-reads only when a day old', () async {
    final repo = _Repo([_doc('c', now, 3)]);
    make(repo);
    await settle();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect(repo.calls, 1);

    now = now.add(const Duration(hours: 25));
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect(repo.calls, 2);
  });

  group('dismissing', () {
    test('an amber banner is dismissed under dismissed_doc_{type}_{expires_at}', () async {
      final doc = _doc('a', now, 20);
      final c = make(_Repo([doc, _doc('b', now, 25)]));
      await settle();
      expect(c.banners.map((s) => s.type), ['a', 'b']);
      await c.dismiss(c.banners.first);
      expect(c.banners.map((s) => s.type), ['b']);
      expect(store.read<int>('dismissed_doc_a_${doc.expiresOn}'), now.millisecondsSinceEpoch);
    });

    test('a red banner cannot be dismissed', () async {
      final c = make(_Repo([_doc('a', now, 5)]));
      await settle();
      await c.dismiss(c.banners.single);
      expect(c.banners, hasLength(1));
      expect(store.keys.where((k) => k.startsWith('dismissed_doc_')), isEmpty);
    });

    test('it comes back after 24 hours', () async {
      final repo = _Repo([_doc('a', now, 20)]);
      final c = make(repo);
      await settle();
      await c.dismiss(c.banners.single);
      expect(c.banners, isEmpty);

      now = now.add(const Duration(hours: 23, minutes: 59));
      await c.checkIfDue();
      expect(c.banners, isEmpty);

      now = now.add(const Duration(minutes: 2));
      await c.checkIfDue(); // also re-reads (24 h passed since the last read)
      expect(c.banners.single.type, 'a');
    });

    test('it stays dismissed across a restart within the day', () async {
      final repo = _Repo([_doc('a', now, 20)]);
      var c = make(repo);
      await settle();
      await c.dismiss(c.banners.single);
      Get.delete<DocumentExpiryBannerController>();

      now = now.add(const Duration(hours: 1));
      c = make(_Repo([]));
      await settle();
      expect(c.banners, isEmpty);
    });

    test('a changed expiry date (a renewal) shows again at once', () async {
      final repo = _Repo([_doc('a', now, 20)]);
      final c = make(repo);
      await settle();
      await c.dismiss(c.banners.single);
      expect(c.banners, isEmpty);

      repo.rows = [_doc('a', now, 25)]; // a new date for the same document
      await c.check();
      expect(c.banners.single.type, 'a');
    });

    test('a dismissed amber banner that turns red shows again (it can no longer be hidden)', () async {
      final repo = _Repo([_doc('a', now, 8)]);
      final c = make(repo);
      await settle();
      await c.dismiss(c.banners.single);
      expect(c.banners, isEmpty);

      now = now.add(const Duration(days: 2)); // now 6 days away: red
      await c.checkIfDue();
      expect(c.banners.single.isCritical, isTrue);
    });
  });

  group('another driver on the same phone', () {
    test('does not inherit dismissals or the cached list', () async {
      final doc = _doc('a', now, 20);
      var c = make(_Repo([doc]));
      await settle();
      await c.dismiss(c.banners.single);
      Get.delete<DocumentExpiryBannerController>();

      owner = 'driver-2';
      final repo = _Repo([doc]);
      c = make(repo);
      await settle();
      expect(repo.calls, 1); // the cache was dropped, so it read again
      expect(c.banners.single.type, 'a'); // and nothing is dismissed
    });

    test('an unknown owner (not signed in) wipes nothing', () async {
      final doc = _doc('a', now, 20);
      var c = make(_Repo([doc]));
      await settle();
      await c.dismiss(c.banners.single);
      Get.delete<DocumentExpiryBannerController>();
      owner = '';
      c = make(_Repo([doc]));
      await settle();
      expect(c.banners, isEmpty); // still dismissed
    });
  });

  test('reportHeight ignores sub-pixel changes', () async {
    final c = make(_Repo([]));
    c.reportHeight(100);
    expect(c.reservedHeight.value, 100);
    c.reportHeight(100.2);
    expect(c.reservedHeight.value, 100);
    c.reportHeight(0);
    expect(c.reservedHeight.value, 0);
  });
}
