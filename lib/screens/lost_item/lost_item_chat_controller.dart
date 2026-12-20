import 'dart:async';

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:get/get.dart';
import 'package:riden_driver_app/models/lost_item.dart';
import 'package:riden_driver_app/services/lost_item_firebase.dart';
import 'package:riden_driver_app/services/lost_item_inbox.dart';
import 'package:riden_driver_app/services/lost_item_realtime.dart';
import 'package:riden_driver_app/services/lost_item_repository.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

/// State machine for one lost-item chat.
///
///  * History comes from `GET /rides/{id}/lost-item` when the screen opens.
///  * New messages are RECEIVED over a Firebase Realtime Database listener
///    (when the thread says `chat.enabled`), and SENT only through REST.
///  * While realtime isn't delivering — not enabled, not signed in, offline,
///    permission denied — a GET every [pollInterval] takes over.
///  * Messages are de-duplicated by id and kept sorted by timestamp.
///  * A resolved or expired case is closed: no sending, no more listening.
///
/// All I/O is injected, so the whole thing runs in unit tests with a fake
/// repository and a fake feed.
class LostItemChatController extends GetxController {
  LostItemChatController({
    required this.rideId,
    LostItemRepository? repo,
    LostItemRealtime? realtime,
    DateTime Function()? now,
    this.pollInterval = const Duration(seconds: 8),
    Timer Function(Duration, void Function(Timer))? periodic,
    void Function(String title, String message)? toast,
    VoidCallback? onIncomingMessage,
  }) : _repo = repo ?? LostItemRepository.I,
       _realtime = realtime ?? LostItemFirebase.I,
       _now = now ?? DateTime.now,
       _periodic = periodic ?? Timer.periodic,
       _toast =
           toast ??
           ((title, message) =>
               RidenSnackbar.error(title: title, message: message)),
       _onIncoming = onIncomingMessage ?? RidenSnackbar.playMessageSound;

  /// The REST limit on one message.
  static const int maxMessageLength = 500;

  final String rideId;
  final Duration pollInterval;

  final LostItemRepository _repo;
  final LostItemRealtime _realtime;
  final DateTime Function() _now;
  final Timer Function(Duration, void Function(Timer)) _periodic;
  final void Function(String title, String message) _toast;
  final VoidCallback _onIncoming;

  // ── Open controllers, so a push can reach the chat that's on screen ──
  static final Map<String, LostItemChatController> _open = {};

  /// The controller of the chat currently open for [rideId], if any.
  static LostItemChatController? openFor(String rideId) => _open[rideId];

  // ── Observable state ──
  final messages = <LostItemMessage>[].obs;
  final description = ''.obs;
  final caseNumber = ''.obs;

  /// open | resolved | expired.
  final status = 'open'.obs;
  final expiresAt = Rxn<DateTime>();

  /// True until the first load settles.
  final loading = true.obs;

  /// Why the first load failed (null otherwise); the screen offers Retry.
  final loadError = RxnString();

  /// A later refresh failed: keep showing what we have, say we're retrying.
  final offline = false.obs;
  final sending = false.obs;
  final resolving = false.obs;

  /// The realtime listener is up and connected (messages arrive without polling).
  final realtimeLive = false.obs;

  bool get chatClosed => status.value != 'open';
  bool get canSend => !chatClosed && !sending.value;

  // ── Internals ──
  final Map<String, LostItemMessage> _byId = {};
  final Map<String, String> _idBySignature = {};
  Future<void>? _reloading;
  bool _reloadAgain = false;

  Timer? _poll;
  LostItemFeed? _feed;
  List<StreamSubscription<Object?>> _subs = [];
  LostItemChatInfo? _chat;
  bool _started = false;
  bool _disposed = false;
  bool _opening = false;
  bool _connected = false;
  bool _feedFailed = false;
  bool _reauthTried = false;

  /// The first successful GET has landed — from then on a new message from the
  /// passenger is "incoming" (before that it is just history).
  bool _synced = false;

  /// Realtime is delivering, so a poll tick has nothing to add.
  bool get _realtimeHealthy => _feed != null && _connected;

  /// Opens the chat: loads history and starts the poll timer. Safe to call
  /// more than once.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    _open[rideId] = this;
    LostItemInbox.I.remove(rideId);
    _poll = _periodic(pollInterval, (_) => _onPoll());
    await reload();
  }

  @override
  void onInit() {
    super.onInit();
    // Findable by pushes from the moment the screen is built.
    _open[rideId] = this;
  }

  /// Runs after the first frame (not during the build that created the
  /// controller, where the inbox change would dirty widgets mid-build).
  @override
  void onReady() {
    super.onReady();
    unawaited(start());
  }

  /// Stops listening and polling. Also what GetX runs when the controller is
  /// deleted; safe to call twice.
  void shutdown() => onClose();

  @override
  void onClose() {
    _disposed = true;
    if (identical(_open[rideId], this)) _open.remove(rideId);
    _poll?.cancel();
    _poll = null;
    _dropFeed();
    super.onClose();
  }

  // ───────────────────────── loading ─────────────────────────

  /// Re-reads the thread (history + status). (Not named `refresh`:
  /// GetxController already has one.)
  ///
  /// Requests that arrive while a read is in flight are coalesced into ONE
  /// follow-up read, so the result always reflects the state at (or after) the
  /// latest request — a push saying "new message" must not be answered by a
  /// GET that began before the message was stored.
  Future<void> reload() {
    final running = _reloading;
    if (running != null) {
      _reloadAgain = true;
      return running;
    }
    return _reloading = _runReload();
  }

  Future<void> _runReload() async {
    try {
      do {
        _reloadAgain = false;
        await _refreshOnce();
      } while (_reloadAgain && !_disposed);
    } finally {
      _reloading = null;
    }
  }

  Future<void> _refreshOnce() async {
    try {
      final c = await _repo.fetch(rideId);
      if (_disposed) return;
      loading.value = false;
      loadError.value = null;
      offline.value = false;
      _apply(c);
      if (!chatClosed) {
        unawaited(_startRealtime(c.chat));
      } else {
        _stopLive();
      }
    } on LostItemFailure catch (e) {
      if (_disposed) return;
      loading.value = false;
      if (_synced) {
        offline.value = true;
      } else {
        loadError.value = e.message;
      }
    }
  }

  void _apply(LostItemCase c) {
    description.value = c.description;
    caseNumber.value = c.caseNumber;
    expiresAt.value = c.expiresAt;
    _merge(c.messages);
    _synced = true;
    // The server's status is authoritative (resolved beats expired). Its
    // expiry runs on the server clock: a phone clock that runs ahead must
    // not close a case the server still has open, so expires_at is only
    // used for the countdown and to know when to ask again.
    if (c.status != 'open') {
      _setStatus(c.status, fresh: true);
    }
  }

  /// Only ever moves forward: an open case can close, a closed one never
  /// reopens, and "resolved" is not downgraded to "expired".
  ///
  /// [fresh] means the status came from a read that has just been made, so
  /// there is nothing left to catch up on.
  void _setStatus(String next, {bool fresh = false}) {
    final current = status.value;
    if (current == next) return;
    if (current == 'resolved') return;
    status.value = next;
    if (next != 'open') {
      LostItemInbox.I.remove(rideId);
      if (fresh) {
        _stopLive();
      } else {
        // One last read so the transcript includes anything sent just before.
        unawaited(_finalRefresh());
      }
    }
  }

  Future<void> _finalRefresh() async {
    await reload();
    _stopLive();
  }

  // ───────────────────────── messages ─────────────────────────

  void _merge(Iterable<LostItemMessage> incoming) {
    var changed = false;
    var newFromPassenger = false;
    for (final m in incoming) {
      final existing = _byId[m.id];
      if (existing != null) {
        if (existing != m) {
          // The same message again, with the server's version of it (e.g. its
          // real timestamp replacing the one we stamped on send).
          final twin = _idBySignature[m.signature];
          if (twin != null && twin != m.id) _byId.remove(twin);
          _byId[m.id] = m;
          _idBySignature[m.signature] = m.id;
          changed = true;
        }
        continue;
      }
      final twin = _idBySignature[m.signature];
      if (twin != null && twin != m.id) continue; // same message, other id
      _byId[m.id] = m;
      _idBySignature[m.signature] = m.id;
      changed = true;
      if (_synced && !m.isDriver) newFromPassenger = true;
    }
    if (!changed) return;
    final sorted = _byId.values.toList()
      ..sort((a, b) {
        final c = a.timestamp.compareTo(b.timestamp);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    messages.assignAll(sorted);
    if (newFromPassenger && !chatClosed) _onIncoming();
  }

  // ───────────────────────── realtime ─────────────────────────

  Future<void> _startRealtime(
    LostItemChatInfo chat, {
    bool forceReauth = false,
  }) async {
    if (_feed != null ||
        _opening ||
        _feedFailed ||
        _disposed ||
        chatClosed ||
        !chat.enabled) {
      return;
    }
    _chat = chat;
    _opening = true;
    try {
      final feed = await _realtime.open(
        rideId,
        databaseUrl: chat.databaseUrl,
        forceReauth: forceReauth,
      );
      if (_disposed || chatClosed) {
        await feed.close();
        return;
      }
      _feed = feed;
      _connected = false;
      _subs = [
        feed.messages.listen(_onFeedMessage, onError: _onFeedError),
        feed.status.listen(_onFeedStatus, onError: _onFeedError),
        // A broken connectivity probe just leaves polling in charge.
        feed.connected.listen(_onFeedConnected, onError: (_) {}),
      ];
    } catch (_) {
      // Not configured / not signed in / Firebase missing: poll instead.
      _feedFailed = true;
    } finally {
      _opening = false;
    }
  }

  void _onFeedMessage(LostItemMessage m) {
    _markLive();
    _merge([m]);
  }

  void _onFeedStatus(String s) {
    _markLive();
    if (s != 'open') _setStatus(s == 'resolved' ? 'resolved' : 'expired');
  }

  void _onFeedConnected(bool up) {
    _connected = up;
    realtimeLive.value = up;
  }

  void _markLive() {
    _connected = true;
    realtimeLive.value = true;
  }

  /// A listener error (typically permission denied: the sign-in was rejected
  /// or has lapsed). Retry once with a freshly minted token, then give up and
  /// leave the poll in charge.
  void _onFeedError(Object error) {
    _dropFeed();
    final chat = _chat;
    if (_disposed || chatClosed || chat == null) return;
    if (!_reauthTried) {
      _reauthTried = true;
      unawaited(_startRealtime(chat, forceReauth: true));
    } else {
      _feedFailed = true;
    }
  }

  void _dropFeed() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs = [];
    final feed = _feed;
    _feed = null;
    _connected = false;
    realtimeLive.value = false;
    if (feed != null) unawaited(feed.close());
  }

  /// Nothing more can arrive: stop listening and polling.
  void _stopLive() {
    _poll?.cancel();
    _poll = null;
    _dropFeed();
  }

  // ───────────────────────── polling ─────────────────────────

  void _onPoll() {
    if (_disposed) return;
    if (_checkExpiry()) return;
    if (chatClosed) return;
    if (_realtimeHealthy) return;
    unawaited(reload());
  }

  /// Past expires_at by the phone's clock: ask the server, which decides.
  /// Returns whether a re-read was started.
  bool _checkExpiry() {
    final exp = expiresAt.value;
    if (status.value == 'open' && exp != null && !_now().isBefore(exp)) {
      unawaited(reload());
      return true;
    }
    return false;
  }

  // ───────────────────────── actions ─────────────────────────

  /// Sends [text] through REST. Returns true when it went; on failure the
  /// caller keeps the text in the box so nothing the driver typed is lost.
  Future<bool> send(String text) async {
    final t = text.trim();
    if (t.isEmpty) return false;
    if (sending.value) return false; // no double-send
    if (t.length > maxMessageLength) {
      _toast(
        'Message too long',
        'Keep it under $maxMessageLength characters (it\'s ${t.length}).',
      );
      return false;
    }
    _checkExpiry();
    if (chatClosed) {
      _toast(
        'Chat closed',
        'This case is closed, so no more messages can be sent.',
      );
      return false;
    }
    sending.value = true;
    try {
      final id = await _repo.sendMessage(rideId, t);
      if (id.isNotEmpty) {
        _merge([
          LostItemMessage(
            id: id,
            senderRole: 'driver',
            text: t,
            timestamp: _now().toUtc(),
          ),
        ]);
      }
      // Pull the server's copy (its own timestamp) and anything we missed.
      unawaited(reload());
      return true;
    } on LostItemFailure catch (e) {
      if (e.kind == LostItemFailureKind.closed) {
        // Resolved or expired under us: learn which and lock the input.
        unawaited(reload());
      }
      _toast('Message not sent', e.message);
      return false;
    } finally {
      sending.value = false;
    }
  }

  /// Marks the case resolved. The screen confirms with the driver first.
  Future<bool> resolve() async {
    if (resolving.value || chatClosed) return false;
    resolving.value = true;
    try {
      await _repo.resolve(rideId);
      _setStatus('resolved');
      return true;
    } on LostItemFailure catch (e) {
      if (e.kind == LostItemFailureKind.closed) unawaited(reload());
      _toast('Couldn\'t mark as resolved', e.message);
      return false;
    } finally {
      resolving.value = false;
    }
  }

  /// A push about this ride arrived while the chat is on screen.
  void onPush(String kind) {
    switch (kind) {
      case 'LOST_ITEM_RESOLVED':
        _setStatus('resolved');
        break;
      default: // LOST_ITEM, LOST_ITEM_MESSAGE
        unawaited(reload());
    }
  }
}
