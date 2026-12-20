import 'dart:async';

import 'package:riden_driver_app/models/lost_item.dart';
import 'package:riden_driver_app/services/lost_item_realtime.dart';
import 'package:riden_driver_app/services/lost_item_repository.dart';

/// Shared fakes for the lost-item tests: no network, no Firebase, no timers.

final DateTime t0 = DateTime.utc(2026, 10, 2, 12, 0, 0);

LostItemMessage msg(
  String id,
  String role,
  String text, {
  int minute = 0,
  int second = 0,
}) => LostItemMessage(
  id: id,
  senderRole: role,
  text: text,
  timestamp: t0.add(Duration(minutes: minute, seconds: second)),
);

LostItemCase makeCase({
  String status = 'open',
  bool chatEnabled = true,
  String? databaseUrl,
  List<LostItemMessage> messages = const [],
  DateTime? expiresAt,
  String description = 'Black wallet with a blue card',
}) => LostItemCase(
  caseId: 'case-1',
  caseNumber: 'LI-0001',
  rideId: 'ride-1',
  status: status,
  description: description,
  expiresAt: expiresAt ?? t0.add(const Duration(days: 3)),
  chat: LostItemChatInfo(
    enabled: chatEnabled,
    firebasePath: 'lost_items/ride-1',
    databaseUrl: databaseUrl,
  ),
  messages: messages,
);

/// A repository whose answers the test controls.
class FakeLostItemRepo extends LostItemRepository {
  FakeLostItemRepo()
    : super(send: (m, u, {body}) => throw UnimplementedError());

  LostItemCase? thread;
  LostItemFailure? fetchFailure;
  LostItemFailure? sendFailure;
  LostItemFailure? resolveFailure;
  int fetchCalls = 0;
  final List<String> sent = [];
  int resolveCalls = 0;
  int _nextId = 1;

  /// When set, sendMessage waits for it (to hold a send "in flight").
  Completer<void>? sendGate;

  /// When set, fetch waits for it — after taking its snapshot, like a real GET
  /// that was answered before the gate opened.
  Completer<void>? fetchGate;

  @override
  Future<LostItemCase> fetch(String rideId) async {
    fetchCalls++;
    final f = fetchFailure;
    if (f != null) throw f;
    final snapshot = thread!;
    final gate = fetchGate;
    if (gate != null) await gate.future;
    return snapshot;
  }

  @override
  Future<String> sendMessage(String rideId, String text) async {
    sent.add(text);
    final gate = sendGate;
    if (gate != null) await gate.future;
    final f = sendFailure;
    if (f != null) throw f;
    return 'sent-${_nextId++}';
  }

  @override
  Future<void> resolve(String rideId) async {
    resolveCalls++;
    final f = resolveFailure;
    if (f != null) throw f;
  }
}

class FakeFeed implements LostItemFeed {
  final _messages = StreamController<LostItemMessage>.broadcast();
  final _status = StreamController<String>.broadcast();
  final _connected = StreamController<bool>.broadcast();
  bool closed = false;

  @override
  Stream<LostItemMessage> get messages => _messages.stream;
  @override
  Stream<String> get status => _status.stream;
  @override
  Stream<bool> get connected => _connected.stream;

  void emit(LostItemMessage m) => _messages.add(m);
  void emitStatus(String s) => _status.add(s);
  void emitConnected(bool up) => _connected.add(up);
  void fail(Object e) => _messages.addError(e);

  @override
  Future<void> close() async {
    closed = true;
  }
}

class FakeRealtime implements LostItemRealtime {
  final List<FakeFeed> feeds = [];
  final List<bool> forceReauthFlags = [];
  final List<String?> databaseUrls = [];
  Object? openFailure;

  /// When set, open waits for it (a sign-in still in progress).
  Completer<void>? openGate;
  int signOuts = 0;

  FakeFeed get feed => feeds.last;

  @override
  Future<LostItemFeed> open(
    String rideId, {
    String? databaseUrl,
    bool forceReauth = false,
  }) async {
    forceReauthFlags.add(forceReauth);
    databaseUrls.add(databaseUrl);
    final gate = openGate;
    if (gate != null) await gate.future;
    final f = openFailure;
    if (f != null) throw f;
    final feed = FakeFeed();
    feeds.add(feed);
    return feed;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
  }
}

/// Stands in for Timer.periodic: the test fires ticks by hand.
class FakePoller {
  void Function(Timer)? _callback;
  Duration? interval;
  bool cancelled = false;
  int created = 0;
  late final _FakeTimer _timer = _FakeTimer(this);

  Timer create(Duration d, void Function(Timer) callback) {
    created++;
    interval = d;
    _callback = callback;
    cancelled = false;
    return _timer;
  }

  /// Fires one poll tick (a no-op once the timer was cancelled).
  void tick() {
    if (cancelled) return;
    _callback?.call(_timer);
  }
}

class _FakeTimer implements Timer {
  _FakeTimer(this._poller);
  final FakePoller _poller;

  @override
  void cancel() => _poller.cancelled = true;

  @override
  bool get isActive => !_poller.cancelled;

  @override
  int get tick => 0;
}
