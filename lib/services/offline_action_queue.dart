import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:riden_driver_app/services/connection_monitor.dart';
import 'package:riden_driver_app/utils/timer_factory.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What a saved tap or post was.
enum QueuedKind {
  arrive,
  start,
  complete,
  location;

  /// A driver tap (shown in the banner), as opposed to a location post.
  bool get isAction => this != location;

  /// The chip's word for it ("Arrived, Start Ride").
  String get label {
    switch (this) {
      case arrive:
        return 'Arrived';
      case start:
        return 'Start Ride';
      case complete:
        return 'Drop Off Complete';
      case location:
        return 'Location';
    }
  }

  /// How far along the ride this action moves it (see [rideStatusRank]).
  int get targetRank {
    switch (this) {
      case arrive:
        return 1;
      case start:
        return 2;
      case complete:
        return 3;
      case location:
        return 0;
    }
  }
}

/// Where a ride's status sits on the way to done: assigned 0, arrived 1,
/// started 2, completed 3. -1 for a ride that ended another way (cancelled,
/// no-show, ...) and null for a status this app does not know.
int? rideStatusRank(String? status) {
  switch ((status ?? '').toLowerCase()) {
    case 'driver_assigned':
    case 'accepted':
      return 0;
    case 'driver_arrived':
    case 'arrived':
      return 1;
    case 'started':
    case 'ongoing':
    case 'active':
    case 'in_progress':
      return 2;
    case 'completed':
    case 'ended_early':
      return 3;
    case 'cancelled':
    case 'expired':
    case 'no_show':
    case 'rejected':
      return -1;
  }
  return null;
}

/// One saved tap or location post.
@immutable
class QueuedItem {
  const QueuedItem({
    required this.seq,
    required this.kind,
    required this.rideId,
    required this.at,
    this.data = const {},
  });

  /// Enqueue order. Replay runs in this order.
  final int seq;
  final QueuedKind kind;
  final String rideId;
  final DateTime at;

  /// A location post's `lat`, `lng` and `heading`.
  final Map<String, Object?> data;

  Map<String, Object?> toJson() => {
    'seq': seq,
    'kind': kind.name,
    'ride': rideId,
    'at': at.toIso8601String(),
    'data': data,
  };

  static QueuedItem? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = QueuedKind.values.where((k) => k.name == j['kind']);
    final at = DateTime.tryParse('${j['at']}');
    final seq = j['seq'];
    if (kind.isEmpty || at == null || seq is! int) return null;
    final data = j['data'];
    return QueuedItem(
      seq: seq,
      kind: kind.first,
      rideId: '${j['ride']}',
      at: at,
      data: data is Map ? Map<String, Object?>.from(data) : const {},
    );
  }
}

/// What happened when one saved item was replayed.
enum ReplayOutcome {
  /// The server took it.
  sent,

  /// The server was already past it (an earlier attempt landed, or the ride
  /// moved on): nothing was sent. This is what keeps a replay from
  /// double-completing a ride.
  alreadyAdvanced,

  /// The ride ended another way (cancelled, no-show...): this item and every
  /// later one for the ride are dropped.
  rideEnded,

  /// The server wants the driver back in the app (the pickup PIN): this item
  /// and every later one for the ride are dropped and the driver is told.
  needsDriver,

  /// Still no network: stop here, keep the item, try again later.
  retryLater,

  /// The server refused it for good: dropped.
  rejected,
}

/// Replays one item against the server. Provided by the booking layer, which
/// owns the authenticated HTTP.
typedef QueueReplayer = Future<ReplayOutcome> Function(QueuedItem item);

/// Where the saved items live between launches.
abstract class OfflineQueueStore {
  Future<List<Map<String, Object?>>> load();
  Future<void> save(List<Map<String, Object?>> items);
}

class MemoryOfflineQueueStore implements OfflineQueueStore {
  List<Map<String, Object?>> items = [];

  @override
  Future<List<Map<String, Object?>>> load() async => items;

  @override
  Future<void> save(List<Map<String, Object?>> next) async => items = next;
}

class PrefsOfflineQueueStore implements OfflineQueueStore {
  static const _key = 'p1_offline_action_queue';

  @override
  Future<List<Map<String, Object?>>> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return [];
      final list = json.decode(raw);
      if (list is! List) return [];
      return [
        for (final e in list)
          if (e is Map) Map<String, Object?>.from(e),
      ];
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> save(List<Map<String, Object?>> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (items.isEmpty) {
        await prefs.remove(_key);
      } else {
        await prefs.setString(_key, json.encode(items));
      }
    } catch (_) {}
  }
}

/// Saves the driver's Arrive / Start / Complete taps and the app's location
/// posts while the phone is offline, and replays them IN ORDER when it is back
/// (design preview, screen 04).
///
///  * Taps are never lost: they persist across an app restart.
///  * Replay is idempotent. Before each tap is sent the ride's status is read;
///    if the server is already at or past that step the tap is skipped, so a
///    ride is never completed twice and a late replay cannot move a ride
///    backwards.
///  * A repeated tap of the same step for the same ride is not saved twice.
///  * Location posts are kept in order between the taps, newest [maxLocations]
///    only, so a long outage cannot grow without bound.
class OfflineActionQueue extends ChangeNotifier {
  OfflineActionQueue({
    OfflineQueueStore? store,
    ConnectionMonitor? monitor,
    TimerFactory? timer,
    DateTime Function()? now,
    this.maxLocations = 120,
    this.retryEvery = const Duration(seconds: 5),
  }) : _store = store ?? PrefsOfflineQueueStore(),
       _monitor = monitor ?? ConnectionMonitor.I,
       _timer = timer ?? Timer.new,
       _now = now ?? DateTime.now;

  /// The app's queue.
  static final OfflineActionQueue I = OfflineActionQueue();

  final OfflineQueueStore _store;
  final ConnectionMonitor _monitor;
  final TimerFactory _timer;
  final DateTime Function() _now;
  final int maxLocations;
  final Duration retryEvery;

  /// Set by the booking layer.
  QueueReplayer? replayer;

  /// Told when the driver has to act again (see [ReplayOutcome.needsDriver]).
  void Function(String message)? onNotice;

  final List<QueuedItem> _items = [];
  int _seq = 0;
  bool _flushing = false;
  bool _attached = false;
  Timer? _retry;

  /// Taps sent by the last replay that sent something, and when it ended.
  int lastSentCount = 0;
  DateTime? lastFlushAt;

  /// Every saved item, oldest first.
  List<QueuedItem> get items => List.unmodifiable(_items);

  /// The saved driver taps (not location posts), oldest first.
  List<QueuedItem> get actions =>
      _items.where((i) => i.kind.isAction).toList(growable: false);

  bool get hasActions => _items.any((i) => i.kind.isAction);
  bool get isFlushing => _flushing;
  bool get isEmpty => _items.isEmpty;

  /// Loads what a previous run saved, and starts replaying whenever the
  /// connection comes back.
  Future<void> init() async {
    if (!_attached) {
      _attached = true;
      _monitor.addListener(_onLink);
    }
    final saved = await _store.load();
    for (final j in saved) {
      final item = QueuedItem.fromJson(j);
      if (item == null) continue;
      _items.add(item);
      if (item.seq >= _seq) _seq = item.seq + 1;
    }
    _items.sort((a, b) => a.seq.compareTo(b.seq));
    if (_items.isNotEmpty) {
      notifyListeners();
      if (!_monitor.isOffline) unawaited(flush());
    }
  }

  /// Saves a driver tap. False (not saved) when the same step for the same
  /// ride is already waiting.
  bool enqueueAction(QueuedKind kind, String rideId) {
    assert(kind.isAction);
    final dup = _items.any((i) => i.kind == kind && i.rideId == rideId);
    if (dup) return false;
    _add(QueuedItem(seq: _seq++, kind: kind, rideId: rideId, at: _now()));
    return true;
  }

  /// Saves a location post.
  void enqueueLocation(String rideId, double lat, double lng, double? heading) {
    _add(
      QueuedItem(
        seq: _seq++,
        kind: QueuedKind.location,
        rideId: rideId,
        at: _now(),
        data: {'lat': lat, 'lng': lng, 'heading': heading},
      ),
    );
    final locations = _items.where((i) => i.kind == QueuedKind.location).toList();
    for (var i = 0; i < locations.length - maxLocations; i++) {
      _items.remove(locations[i]);
    }
  }

  /// Forgets everything saved for [rideId] (the ride is over by other means).
  void dropRide(String rideId) {
    final before = _items.length;
    _items.removeWhere((i) => i.rideId == rideId);
    if (_items.length != before) _changed();
  }

  /// Forgets everything (sign-out).
  void clear() {
    if (_items.isEmpty) return;
    _items.clear();
    _changed();
  }

  /// Replays the saved items in order. Stops at the first one that needs the
  /// network again. Safe to call at any time; one replay runs at a time.
  Future<void> flush() async {
    final replay = replayer;
    if (_flushing || replay == null || _items.isEmpty) return;
    _flushing = true;
    var sent = 0;
    var stalled = false;
    notifyListeners();
    try {
      while (_items.isNotEmpty) {
        final item = _items.first;
        final outcome = await replay(item);
        if (outcome == ReplayOutcome.retryLater) {
          stalled = true;
          break;
        }
        _settle(item, outcome);
        if (outcome == ReplayOutcome.sent && item.kind.isAction) sent++;
        await _persist();
      }
    } finally {
      _flushing = false;
      if (sent > 0) {
        lastSentCount = sent;
        lastFlushAt = _now();
      }
      if (stalled) _scheduleRetry();
      notifyListeners();
    }
  }

  void _settle(QueuedItem item, ReplayOutcome outcome) {
    _items.remove(item);
    switch (outcome) {
      case ReplayOutcome.rideEnded:
        _items.removeWhere((i) => i.rideId == item.rideId);
      case ReplayOutcome.needsDriver:
        _items.removeWhere((i) => i.rideId == item.rideId);
        onNotice?.call(
          "Start Ride needs the rider's pickup PIN. Open the trip and "
          'tap Start Ride again.',
        );
      case ReplayOutcome.sent:
      case ReplayOutcome.alreadyAdvanced:
      case ReplayOutcome.rejected:
      case ReplayOutcome.retryLater:
        break;
    }
  }

  void _add(QueuedItem item) {
    _items.add(item);
    _changed();
    // Online but behind (a post failed, or older ones are still waiting):
    // start replaying now rather than waiting for the next link change.
    if (!_monitor.isOffline && !_flushing && replayer != null) {
      scheduleMicrotask(() => unawaited(flush()));
    }
  }

  void _changed() {
    unawaited(_persist());
    notifyListeners();
  }

  Future<void> _persist() =>
      _store.save([for (final i in _items) i.toJson()]);

  void _onLink() {
    if (_monitor.isOffline) {
      _retry?.cancel();
      _retry = null;
    } else {
      unawaited(flush());
    }
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = _timer(retryEvery, () {
      _retry = null;
      if (!_monitor.isOffline) unawaited(flush());
    });
  }

  @override
  void dispose() {
    _retry?.cancel();
    if (_attached) _monitor.removeListener(_onLink);
    super.dispose();
  }
}
