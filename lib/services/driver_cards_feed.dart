import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/arsb_card_queue.dart';
import 'package:riden_driver_app/services/document_expiry_push.dart';
import 'package:riden_driver_app/services/driver_sos.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

String _text(Object? v) => v == null ? '' : v.toString().trim();

/// What a server-fed card's button does: `open_sos`, `open_map`,
/// `open_documents`. Anything else keeps the label but only closes the card.
class DriverCardAction {
  const DriverCardAction({required this.type, required this.label});

  final String type;
  final String label;

  static DriverCardAction? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final label = _text(raw['label']);
    if (label.isEmpty) return null;
    return DriverCardAction(type: _text(raw['type']), label: label);
  }
}

/// One card of GET /drivers/me/cards (or a `driver_card` socket frame):
/// `{id, kind, priority, eyebrow, title, body, badge, money, expires_at,
/// action: {type, label, params} | null}`. Parsed tolerantly: a card with no
/// id, an unknown kind, nothing to say, or already expired is dropped.
class DriverCard {
  const DriverCard({
    required this.id,
    required this.kind,
    required this.title,
    this.body = '',
    this.eyebrow = '',
    this.badge,
    this.money,
    this.expiresAt,
    this.action,
  });

  final String id;
  final ArsbCardKind kind;
  final String title;
  final String body;
  final String eyebrow;
  final String? badge;
  final String? money;
  final DateTime? expiresAt;
  final DriverCardAction? action;

  /// The server's `kind` strings (snake_case) and the app's kinds.
  static const Map<String, ArsbCardKind> kinds = {
    'anomaly': ArsbCardKind.anomaly,
    'thrust': ArsbCardKind.thrust,
    'brief': ArsbCardKind.brief,
    'next_ride': ArsbCardKind.nextRide,
    'nextride': ArsbCardKind.nextRide,
  };

  static DriverCard? tryParse(Object? raw, {DateTime? now}) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final kind = kinds[_text(raw['kind']).toLowerCase()];
    if (id.isEmpty || kind == null) return null;
    final title = _text(raw['title']);
    final body = _text(raw['body']);
    if (title.isEmpty && body.isEmpty) return null;
    final until = DateTime.tryParse(_text(raw['expires_at']))?.toLocal();
    if (until != null && !(now ?? DateTime.now()).isBefore(until)) return null;
    return DriverCard(
      id: id,
      kind: kind,
      title: title,
      body: body,
      eyebrow: _text(raw['eyebrow']),
      badge: _text(raw['badge']).isEmpty ? null : _text(raw['badge']),
      money: _text(raw['money']).isEmpty ? null : _text(raw['money']),
      expiresAt: until,
      action: DriverCardAction.tryParse(raw['action']),
    );
  }

  /// The cards in a `{"cards": [...]}` body; empty for anything else.
  static List<DriverCard> parseList(String body, {DateTime? now}) {
    try {
      final data = json.decode(body);
      final list = data is Map ? data['cards'] : null;
      if (list is! List) return const [];
      return [for (final c in list) ?tryParse(c, now: now)];
    } catch (_) {
      return const [];
    }
  }
}

/// The server's card feed for the ARSB card queue (P1_CARD_QUEUE): read at
/// go-online and on resume (at most once a [ttl]), and pushed as `driver_card`
/// socket frames. Cards are queued by kind, deduped by id for the session
/// (a card the driver swiped away does not come back on the next read) and
/// dropped once expired. A 404, an error or an empty list queue nothing.
class DriverCardsFeed with WidgetsBindingObserver {
  DriverCardsFeed._();
  static final DriverCardsFeed I = DriverCardsFeed._();

  static const Duration ttl = Duration(seconds: 60);

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// Reads the feed body for the optional position; null on any failure.
  /// Tests swap it.
  @visibleForTesting
  static Future<String?> Function(double? lat, double? lng) fetcher = _fetch;

  /// The driver's position for the request, if known. Tests swap it.
  @visibleForTesting
  static ({double lat, double lng})? Function() position = _position;

  /// Tests swap the queue.
  @visibleForTesting
  static ArsbCardQueue Function() queue = () => ArsbCardQueue.I;

  /// Opens the Documents sheet for an `open_documents` action.
  @visibleForTesting
  static void Function() openDocuments = _openDocuments;

  /// Starts the SOS countdown for an `open_sos` action.
  @visibleForTesting
  static void Function() openSos = _openSos;

  final Map<String, DateTime?> _seen = {};
  DateTime? _fetchedAt;
  Future<void>? _inFlight;
  bool _attached = false;
  Worker? _onlineWorker;

  static bool get _enabled => FeatureFlags.arsbCardQueue;

  /// Hooked to go-online and resume (see [attach]).
  bool get isAttached => _attached;

  /// Hooks go-online and app resume. Idempotent; does nothing (and reads
  /// nothing) while the card queue flag is off.
  void attach() {
    if (_attached || !_enabled) return;
    _attached = true;
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {}
    try {
      final auth = Get.find<AuthController>();
      _onlineWorker = ever(auth.isOnline, (bool on) {
        if (on) unawaited(refresh(force: true));
      });
      if (auth.isOnline.value) unawaited(refresh());
    } catch (_) {}
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    _onlineWorker?.dispose();
    _onlineWorker = null;
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isOnline()) {
      unawaited(refresh());
    }
  }

  static bool _isOnline() {
    try {
      return Get.find<AuthController>().isOnline.value;
    } catch (_) {
      return false;
    }
  }

  /// Reads the feed: not again within [ttl] unless [force]; one read at a time.
  Future<void> refresh({bool force = false}) {
    if (!_enabled) return Future.value();
    final at = _fetchedAt;
    if (!force && at != null && clock().difference(at) < ttl) {
      return Future.value();
    }
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  Future<void> _load() async {
    _fetchedAt = clock();
    try {
      final pos = position();
      final body = await fetcher(pos?.lat, pos?.lng);
      if (body == null) return;
      DriverCard.parseList(body, now: clock()).forEach(enqueue);
    } catch (_) {}
  }

  /// A `driver_card` socket frame (the card itself, plus `event`).
  void onFrame(Map<String, dynamic> frame) {
    if (!_enabled) return;
    final card = DriverCard.tryParse(frame, now: clock());
    if (card != null) enqueue(card);
  }

  /// Queues [card] unless that id was already queued this session.
  bool enqueue(DriverCard card) {
    _forgetExpired();
    if (_seen.containsKey(card.id)) return false;
    _seen[card.id] = card.expiresAt;
    queue().submit(_toArsb(card));
    return true;
  }

  void _forgetExpired() {
    final now = clock();
    _seen.removeWhere((_, until) => until != null && !now.isBefore(until));
  }

  ArsbCard _toArsb(DriverCard c) {
    final a = c.action;
    return ArsbCard(
      id: 'driver-card-${c.id}',
      kind: c.kind,
      eyebrow: c.eyebrow,
      title: c.title,
      body: c.body,
      badge: c.badge,
      money: c.money,
      expiresAt: c.expiresAt,
      actions: a == null
          ? const []
          : [
              ArsbCardAction(
                label: a.label,
                primary: true,
                destructive: a.type == 'open_sos',
                onPressed: () => _act(c, a),
              ),
            ],
    );
  }

  void _act(DriverCard c, DriverCardAction a) {
    queue().remove('driver-card-${c.id}');
    try {
      switch (a.type) {
        case 'open_sos':
          openSos();
        case 'open_documents':
          openDocuments();
        default: // open_map and anything newer: the card just closes.
          break;
      }
    } catch (_) {}
  }

  /// Sign-out: forget what was seen (the queue itself is cleared elsewhere).
  void reset() {
    _seen.clear();
    _fetchedAt = null;
  }

  @visibleForTesting
  void resetForTests() {
    detach();
    reset();
    _inFlight = null;
    clock = DateTime.now;
    fetcher = _fetch;
    position = _position;
    queue = () => ArsbCardQueue.I;
    openDocuments = _openDocuments;
    openSos = _openSos;
  }

  static Future<String?> _fetch(double? lat, double? lng) async {
    final base = Uri.parse(ApiConstants.driverCardsEndpoint);
    final uri = lat == null || lng == null
        ? base
        : base.replace(queryParameters: {'lat': '$lat', 'lng': '$lng'});
    final res = await authedGet(uri, timeout: const Duration(seconds: 8));
    return res.statusCode == 200 ? res.body : null;
  }

  static ({double lat, double lng})? _position() {
    try {
      final p = Get.find<LocationController>().currentPosition;
      return p == null ? null : (lat: p.latitude, lng: p.longitude);
    } catch (_) {
      return null;
    }
  }

  static void _openDocuments() {
    DocumentExpiryPush.openDocumentsHook?.call();
  }

  static void _openSos() {
    DriverSos.I.begin(source: SosSource.appButton);
  }
}
