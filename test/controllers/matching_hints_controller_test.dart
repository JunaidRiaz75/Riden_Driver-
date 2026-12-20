import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/matching_hints_controller.dart';
import 'package:riden_driver_app/models/booking_model.dart';
import 'package:riden_driver_app/models/matching_hint.dart';
import 'package:riden_driver_app/services/matching_hints_repository.dart';

import '../support/fake_periodic.dart';

class _Repo implements MatchingHintsRepository {
  _Repo([List<MatchingHint>? first]) : next = first ?? [];
  List<MatchingHint>? next;
  int calls = 0;
  Completer<List<MatchingHint>?>? hold;

  @override
  Future<List<MatchingHint>?> fetch() {
    calls++;
    if (hold != null) return hold!.future;
    return Future.value(next);
  }
}

class _FakeOnce implements Timer {
  _FakeOnce(this.duration, this.callback);
  final Duration duration;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;
  void fire() {
    if (cancelled || fired) return;
    fired = true;
    callback();
  }

  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled && !fired;
  @override
  int get tick => fired ? 1 : 0;
}

MatchingHint _h(String id, {bool warning = false, String? zone}) => MatchingHint(
  id: id,
  message: 'Message $id',
  zoneLabel: zone,
  severity: warning ? MatchingHintSeverity.warning : MatchingHintSeverity.info,
);

BookingModel _booking() => BookingModel.fromJson({'id': 'r1'});

void main() {
  late FakePeriodicFactory periodic;
  late List<_FakeOnce> onces;
  late RxBool online;
  late Rxn<BookingModel> booking;

  setUp(() {
    periodic = FakePeriodicFactory();
    onces = [];
    online = true.obs;
    booking = Rxn<BookingModel>();
  });
  tearDown(Get.reset);

  MatchingHintsController make(_Repo repo) {
    final c = MatchingHintsController(
      repository: repo,
      online: online,
      booking: booking,
      periodic: periodic.call,
      once: (d, cb) {
        final t = _FakeOnce(d, cb);
        onces.add(t);
        return t;
      },
    );
    c.onInit();
    return c;
  }

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  List<String> ids(MatchingHintsController c) => c.cards.map((e) => e.hint.id).toList();

  group('polling', () {
    test('online and idle: one read now and then every 3 minutes', () async {
      final repo = _Repo([_h('a')]);
      final c = make(repo);
      await settle();
      expect(repo.calls, 1);
      expect(periodic.created.single.period, const Duration(minutes: 3));
      expect(ids(c), ['a']);
      periodic.last.fire();
      await settle();
      expect(repo.calls, 2);
    });

    test('offline: no polling and no request', () async {
      online.value = false;
      final repo = _Repo([_h('a')]);
      final c = make(repo);
      await settle();
      expect(repo.calls, 0);
      expect(periodic.created, isEmpty);
      expect(c.polling, isFalse);
      expect(c.cards, isEmpty);
    });

    test('going online starts it; going offline stops it and clears the cards', () async {
      online.value = false;
      final repo = _Repo([_h('a')]);
      final c = make(repo);
      online.value = true;
      await settle();
      expect(repo.calls, 1);
      expect(ids(c), ['a']);
      online.value = false;
      expect(periodic.last.cancelled, isTrue);
      expect(c.cards, isEmpty);
      expect(c.polling, isFalse);
    });

    test('a booking arriving cancels polling and drops every card at once', () async {
      final repo = _Repo([_h('a'), _h('b')]);
      final c = make(repo);
      await settle();
      expect(ids(c), ['a', 'b']);
      booking.value = _booking();
      expect(periodic.last.cancelled, isTrue);
      expect(c.cards, isEmpty);
      expect(c.stackHeight.value, 0);
      // and even a late tick of the old timer shows nothing
      periodic.last.fire();
      await settle();
      expect(c.cards, isEmpty);
    });

    test('never shows while a ride is active, even if a read is in flight', () async {
      final repo = _Repo()..hold = Completer<List<MatchingHint>?>();
      final c = make(repo);
      await settle();
      booking.value = _booking();
      repo.hold!.complete([_h('late')]);
      await settle();
      expect(c.cards, isEmpty);
    });

    test('a ride that ends starts polling again', () async {
      final repo = _Repo([_h('a')]);
      final c = make(repo);
      await settle();
      booking.value = _booking();
      expect(c.cards, isEmpty);
      booking.value = null;
      await settle();
      expect(periodic.created.length, 2);
      expect(repo.calls, 2);
      expect(ids(c), ['a']);
    });

    test('closing cancels the timer and any exit timers', () async {
      final repo = _Repo([_h('a')]);
      final c = make(repo);
      await settle();
      c.dismiss(c.cards.single);
      c.onClose();
      expect(periodic.last.cancelled, isTrue);
      expect(onces.single.cancelled, isTrue);
      expect(c.polling, isFalse);
    });

    test('concurrent polls run once', () async {
      final repo = _Repo()..hold = Completer<List<MatchingHint>?>();
      final c = make(repo);
      unawaited(c.poll());
      unawaited(c.poll());
      repo.hold!.complete([]);
      await settle();
      expect(repo.calls, 1);
    });
  });

  group('the cards', () {
    test('newest last, in the order the server sent them', () async {
      final c = make(_Repo([_h('a'), _h('b')]));
      await settle();
      expect(ids(c), ['a', 'b']);
    });

    test('a later poll adds new hints at the bottom and does not duplicate', () async {
      final repo = _Repo([_h('a')]);
      final c = make(repo);
      await settle();
      repo.next = [_h('a'), _h('b')];
      await c.poll();
      expect(ids(c), ['a', 'b']);
    });

    test('at most three: a fourth pushes the oldest out with an exit', () async {
      final repo = _Repo([_h('a'), _h('b'), _h('c')]);
      final c = make(repo);
      await settle();
      expect(ids(c), ['a', 'b', 'c']);
      repo.next = [_h('a'), _h('b'), _h('c'), _h('d')];
      await c.poll();
      // the oldest is exiting (still present while it animates) and the newest is in
      expect(c.cards.first.hint.id, 'a');
      expect(c.cards.first.exiting.value, isTrue);
      expect(c.cards.where((e) => !e.exiting.value).map((e) => e.hint.id), ['b', 'c', 'd']);
      expect(onces.single.duration, const Duration(milliseconds: 250));
      onces.single.fire();
      expect(ids(c), ['b', 'c', 'd']);
    });

    test('five at once: only the newest three stay', () async {
      final c = make(_Repo([_h('a'), _h('b'), _h('c'), _h('d'), _h('e')]));
      await settle();
      expect(c.cards.where((e) => !e.exiting.value).map((e) => e.hint.id), ['c', 'd', 'e']);
    });

    test('a hint the server stopped listing leaves', () async {
      final repo = _Repo([_h('a'), _h('b')]);
      final c = make(repo);
      await settle();
      repo.next = [_h('b')];
      await c.poll();
      expect(c.cards.first.exiting.value, isTrue);
      onces.single.fire();
      expect(ids(c), ['b']);
    });

    test('an empty answer clears the stack (with exits)', () async {
      final repo = _Repo([_h('a'), _h('b')]);
      final c = make(repo);
      await settle();
      repo.next = [];
      await c.poll();
      expect(c.cards.every((e) => e.exiting.value), isTrue);
      for (final t in onces) {
        t.fire();
      }
      expect(c.cards, isEmpty);
    });

    test('a failed read keeps what is on screen', () async {
      final repo = _Repo([_h('a')]);
      final c = make(repo);
      await settle();
      repo.next = null;
      await c.poll();
      expect(ids(c), ['a']);
      expect(c.cards.single.exiting.value, isFalse);
    });

    test('dismiss: it exits, is removed, and does not come back on the next poll', () async {
      final repo = _Repo([_h('a'), _h('b')]);
      final c = make(repo);
      await settle();
      c.dismiss(c.cards.first);
      expect(c.cards.first.exiting.value, isTrue);
      onces.single.fire();
      expect(ids(c), ['b']);
      await c.poll();
      expect(ids(c), ['b']);
    });

    test('dismissing twice is harmless', () async {
      final c = make(_Repo([_h('a')]));
      await settle();
      final entry = c.cards.single;
      c.dismiss(entry);
      c.dismiss(entry);
      expect(onces.length, 1);
    });
  });

  test('reportHeight ignores sub-pixel changes', () {
    final c = make(_Repo());
    c.reportHeight(120);
    c.reportHeight(120.3);
    expect(c.stackHeight.value, 120);
    c.reportHeight(0);
    expect(c.stackHeight.value, 0);
  });
}
