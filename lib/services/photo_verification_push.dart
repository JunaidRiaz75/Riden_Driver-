import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:riden_driver_app/Menu/Document/document_expiry_notice.dart';
import 'package:riden_driver_app/models/photo_verification_status.dart';
import 'package:riden_driver_app/services/lost_item_push.dart';

/// The photo-verification pushes (Phase K Item 3), inbox + FCM with a
/// routable `type`:
///
///   photo_verification_challenge  {verification_id, expires_at}
///   photo_verification_approved   {verification_id}
///   photo_verification_rejected   {verification_id, reason, suspended}
///   photo_verification_expired    {verification_id}
///   photo_verification_cleared    {require_new_check}
///
/// Rules, for every delivery path (foreground, tap, cold start, bell):
///   * an open Photo check screen re-reads the server ([changes]);
///   * a challenge opens the Photo check screen — but NEVER while the driver
///     is on a ride: then nothing shows until the trip is over, and a banner
///     says a selfie is needed (the server never challenges mid-ride; this
///     guards a race with an offer being accepted);
///   * the decisions are a notice (an Open action when not on a ride).
/// Side effects are static hooks so the routing is tested without a
/// navigator.
class PhotoVerificationPush {
  const PhotoVerificationPush._();

  static const challenge = 'photo_verification_challenge';
  static const approved = 'photo_verification_approved';
  static const rejected = 'photo_verification_rejected';
  static const expired = 'photo_verification_expired';
  static const cleared = 'photo_verification_cleared';

  static const kinds = {challenge, approved, rejected, expired, cleared};

  static bool isKind(String kind) => kinds.contains(kind);

  // ───────────────────────── hooks ─────────────────────────

  /// Bumped on every one of these pushes: an open Photo check screen
  /// re-reads the server.
  static final changes = ValueNotifier<int>(0);

  /// True while the driver is on a ride (offer, pickup, trip, post-ride
  /// rating): the same rule every other push uses.
  static bool Function() isBusy = () => LostItemPush.isBusy();

  /// Registered by HomeScreen: opens the Photo check screen. Returns false
  /// when it can't (Home isn't up, or a ride screen is).
  static bool Function({String? verificationId, DateTime? expiresAt})?
  openScreenHook;

  static void Function(DocumentExpiryNotice notice) showNotice =
      DocumentExpiryNoticeView.show;

  /// How often a challenge held back by a ride checks whether the ride is
  /// over.
  static Duration deferPoll = const Duration(seconds: 5);

  static bool _deferred = false;
  static String? _deferredId;
  static Timer? _deferTimer;

  /// A challenge arrived mid-ride and is waiting for the trip to end.
  static bool get hasDeferredChallenge => _deferred;

  @visibleForTesting
  static void resetForTest() {
    _deferred = false;
    _deferredId = null;
    _deferTimer?.cancel();
    _deferTimer = null;
  }

  // ───────────────────────── routing ─────────────────────────

  static bool _open({String? id, DateTime? expiresAt}) =>
      openScreenHook?.call(verificationId: id, expiresAt: expiresAt) ?? false;

  /// Acts on one of these payloads. [opened]: a tap on the system
  /// notification, a cold start, or a tap in the bell. Returns true when the
  /// payload was consumed.
  static bool handle({
    required String kind,
    required Map<String, dynamic> data,
    required bool opened,
  }) {
    if (!isKind(kind)) return false;
    changes.value++;
    final id = _str(data['verification_id']);
    final busy = isBusy();

    if (kind == challenge) {
      if (busy) {
        // Never interrupt a live trip: no screen, no notice. The banner
        // comes once the ride is over.
        _defer(id);
        return true;
      }
      final expiresAt = DateTime.tryParse(
        _str(data['expires_at']) ?? '',
      )?.toUtc();
      if (_open(id: id, expiresAt: expiresAt)) return true;
      showNotice(
        DocumentExpiryNotice(
          title: 'Photo check',
          message:
              "Take a quick selfie to confirm it's you before going online.",
          onOpen: openScreenHook == null
              ? null
              : () {
                  if (!isBusy()) _open(id: id, expiresAt: expiresAt);
                },
        ),
      );
      return true;
    }

    if (kind == cleared) {
      // A new decision replaces any challenge still held back.
      _clearDeferred();
      final again = _str(data['require_new_check']) == 'true';
      _notice(
        title: 'Going online is unpaused',
        message: again
            ? "You'll take a quick selfie when you next go online."
            : 'You can go online again.',
        busy: busy,
        opened: false,
      );
      return true;
    }

    _clearDeferred();
    final (title, message) = switch (kind) {
      approved => ('Photo approved', "You're verified — you can go online."),
      rejected => _rejectedCopy(data),
      _ => ('Photo check timed out', photoSuspendedMessage('timeout')),
    };
    _notice(
      title: title,
      message: message,
      busy: busy,
      opened: opened,
      id: id,
    );
    return true;
  }

  static (String, String) _rejectedCopy(Map<String, dynamic> data) {
    final reason = _str(data['reason']);
    final why = reason == null ? '' : 'Reason: $reason. ';
    if (_str(data['suspended']) == 'true') {
      return ('Photo not approved', '$why${photoSuspendedMessage('rejected')}');
    }
    return (
      'Photo not approved',
      '${why}Tap Go Online to take a new selfie.',
    );
  }

  static void _notice({
    required String title,
    required String message,
    required bool busy,
    required bool opened,
    String? id,
  }) {
    if (opened && !busy && _open(id: id)) return;
    showNotice(
      DocumentExpiryNotice(
        title: title,
        message: busy ? '$message You can check it after your ride.' : message,
        onOpen: busy || openScreenHook == null
            ? null
            : () {
                if (!isBusy()) _open(id: id);
              },
      ),
    );
  }

  static void _defer(String? id) {
    _deferred = true;
    _deferredId = id ?? _deferredId;
    _deferTimer ??= Timer.periodic(deferPoll, (_) => flushDeferred());
  }

  static void _clearDeferred() {
    _deferred = false;
    _deferredId = null;
    _deferTimer?.cancel();
    _deferTimer = null;
  }

  /// The trip is over: show the banner for a challenge that arrived during
  /// it. Does nothing while the driver is still on a ride. Returns true when
  /// the banner was shown.
  static bool flushDeferred() {
    if (!_deferred || isBusy()) return false;
    final id = _deferredId;
    _clearDeferred();
    showNotice(
      DocumentExpiryNotice(
        title: 'Photo check needed',
        message:
            "Before you go online again, take a quick selfie to confirm "
            "it's you.",
        onOpen: openScreenHook == null
            ? null
            : () {
                if (!isBusy()) _open(id: id);
              },
      ),
    );
    return true;
  }

  static String? _str(Object? raw) {
    final s = raw?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }
}
