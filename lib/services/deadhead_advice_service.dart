import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/arsb_ui_flags.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/deadhead_advice.dart';
import 'package:riden_driver_app/utils/authed_http.dart';

/// One authenticated GET with its own time limit; tests pass a fake.
typedef DeadheadGet = Future<http.Response> Function(Uri url, Duration timeout);

/// Signed out (no token, e.g. under test): no request at all.
Future<http.Response> _authedSend(Uri url, Duration timeout) {
  if (!Get.isRegistered<AuthController>() ||
      Get.find<AuthController>().token.value.isEmpty) {
    return Future.error(StateError('signed out'));
  }
  return authedGet(url, timeout: timeout);
}

const String kDeadheadAdvicePath = '/ai/skills/deadhead-shield/advice';

/// The "long drive back" advice (Deadhead Shield): the strip on a ride offer
/// and the "Plan your way back" card on the trip.
///
/// AI is additive only. Every read here is fire-and-forget: nothing awaits it,
/// it never throws, and any failure (timeout, 4xx, 5xx, bad JSON, signed out)
/// just leaves the advice null, which shows nothing.
///
///  * Offer: [requestForOffer] once per ride id, `wording=template`, hard
///    2.5 s limit. An answer that lands after the offer ended (accepted,
///    declined, expired) is dropped. Advice is never logged with, and never
///    acts on, the accept / decline.
///  * Trip: [tripAssigned] fetches once (`wording=ai`, 8 s); [tripStarted]
///    refreshes at most once. Failure hides the card.
class DeadheadAdviceService {
  DeadheadAdviceService({DeadheadGet? get}) : _get = get ?? _authedSend;

  static DeadheadAdviceService I = DeadheadAdviceService();

  @visibleForTesting
  static void resetForTests([DeadheadAdviceService? replacement]) {
    I = replacement ?? DeadheadAdviceService();
  }

  static const Duration offerTimeout = Duration(milliseconds: 2500);
  static const Duration tripTimeout = Duration(seconds: 8);

  /// How many rides' advice is kept in memory.
  static const int _keep = 20;

  final DeadheadGet _get;

  static Uri endpoint(String rideId, String wording) {
    final root = ApiConstants.baseUrl.replaceAll('/auth', '');
    return Uri.parse(
      '$root$kDeadheadAdvicePath',
    ).replace(queryParameters: {'ride_id': rideId, 'wording': wording});
  }

  /// One read. Null for "show nothing", whatever went wrong.
  Future<DeadheadAdvice?> fetch(
    String rideId, {
    required String wording,
    required Duration timeout,
  }) async {
    if (rideId.isEmpty) return null;
    try {
      final res = await _get(
        endpoint(rideId, wording),
        timeout,
      ).timeout(timeout);
      if (res.statusCode != 200) return null;
      // UTF-8 whatever the headers say: the copy has "·" and "→".
      return DeadheadAdvice.tryParse(
        jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true)),
      );
    } catch (_) {
      return null;
    }
  }

  // ── offer strip ──────────────────────────────────────────────────────

  final LinkedHashSet<String> _offerAsked = LinkedHashSet<String>();
  final LinkedHashMap<String, ValueNotifier<DeadheadAdvice?>> _offer =
      LinkedHashMap();

  /// The advice for the offer [rideId] (null = no strip).
  ValueListenable<DeadheadAdvice?> offerAdvice(String rideId) =>
      _notifier(_offer, rideId);

  /// An offer for [rideId] just arrived. Starts the one read for it and
  /// returns at once; [isLive] says whether that offer is still on screen
  /// when the answer lands (if not, the answer is dropped).
  void requestForOffer(String rideId, {required bool Function() isLive}) {
    if (!ArsbUiFlags.deadheadShield || rideId.isEmpty) return;
    if (!_offerAsked.add(rideId)) return; // once per offer
    _trim(_offerAsked);
    unawaited(() async {
      final advice = await fetch(
        rideId,
        wording: 'template',
        timeout: offerTimeout,
      );
      bool live;
      try {
        live = isLive();
      } catch (_) {
        live = false;
      }
      if (advice == null || !live) return;
      _notifier(_offer, rideId).value = advice;
    }());
  }

  // ── trip card ────────────────────────────────────────────────────────

  final Set<String> _tripFetched = <String>{};
  final Set<String> _tripRefreshed = <String>{};
  final Map<String, int> _tripSeq = <String, int>{};
  final LinkedHashMap<String, ValueNotifier<DeadheadAdvice?>> _trip =
      LinkedHashMap();

  /// The advice for the trip [rideId] (null = no card).
  ValueListenable<DeadheadAdvice?> tripAdvice(String rideId) =>
      _notifier(_trip, rideId);

  /// The trip was accepted (heading to the pickup): read once.
  void tripAssigned(String rideId) {
    if (!ArsbUiFlags.deadheadShield || rideId.isEmpty) return;
    if (!_tripFetched.add(rideId)) return;
    _readTrip(rideId);
  }

  /// The trip started: the first read if there was none, else the one
  /// refresh. Nothing after that.
  void tripStarted(String rideId) {
    if (!ArsbUiFlags.deadheadShield || rideId.isEmpty) return;
    if (_tripFetched.add(rideId)) {
      _tripRefreshed.add(rideId);
      _readTrip(rideId);
      return;
    }
    if (!_tripRefreshed.add(rideId)) return;
    _readTrip(rideId);
  }

  void _readTrip(String rideId) {
    final seq = (_tripSeq[rideId] ?? 0) + 1;
    _tripSeq[rideId] = seq;
    unawaited(() async {
      final advice = await fetch(rideId, wording: 'ai', timeout: tripTimeout);
      if (_tripSeq[rideId] != seq) return; // a newer read owns the card
      // Hidden on any failure.
      _notifier(_trip, rideId).value = advice;
    }());
  }

  // ── helpers ──────────────────────────────────────────────────────────

  ValueNotifier<DeadheadAdvice?> _notifier(
    LinkedHashMap<String, ValueNotifier<DeadheadAdvice?>> map,
    String rideId,
  ) {
    final existing = map[rideId];
    if (existing != null) return existing;
    final n = ValueNotifier<DeadheadAdvice?>(null);
    map[rideId] = n;
    // Old rides' advice goes. Their notifiers are not disposed: a widget
    // may still be listening, and an orphaned notifier is just garbage.
    while (map.length > _keep) {
      map.remove(map.keys.first);
    }
    return n;
  }

  void _trim(LinkedHashSet<String> s) {
    while (s.length > _keep * 10) {
      s.remove(s.first);
    }
  }
}
