import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/models/staff_message.dart';
import 'package:riden_driver_app/services/lost_item_push.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/widgets/staff_message_popup.dart';

typedef StaffGet = Future<http.Response> Function(Uri url);
typedef StaffPost = Future<http.Response> Function(Uri url, String body);

Future<http.Response> _authedGet(Uri url) => authedGet(url);
Future<http.Response> _authedPost(Uri url, String body) =>
    authedPost(url, body: body);

/// `GET /drivers/me/staff-messages` and `POST .../{id}/ack`. Never throws:
/// a failure (offline, an older server's 404) is null / false, and the app
/// carries on as if there were no messages.
class StaffMessagesApi {
  StaffMessagesApi({StaffGet? get, StaffPost? post})
    : _get = get ?? _authedGet,
      _post = post ?? _authedPost;

  final StaffGet _get;
  final StaffPost _post;

  /// The unresolved messages, oldest first; null when they couldn't be read.
  Future<List<StaffMessage>?> fetch() async {
    try {
      final res = await _get(Uri.parse(ApiConstants.driverStaffMessagesEndpoint));
      if (res.statusCode != 200) return null;
      return StaffMessage.parseList(jsonDecode(res.body));
    } catch (_) {
      return null;
    }
  }

  Future<bool> ack(String id, StaffAck result) async {
    try {
      final res = await _post(
        Uri.parse(ApiConstants.driverStaffMessageAckEndpoint(id)),
        jsonEncode({'result': result.wire}),
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}

/// Where a staff message's buttons go, registered by the screen on top
/// (Home, or the registration sequence over it). Each returns false when it
/// can't open from where the driver is; the action then falls back to
/// Documents.
abstract class StaffMessageNavigator {
  /// One document's upload (a vehicle's when [vehicleId] is set).
  bool openDocument(String key, {String? vehicleId});
  bool openDocuments();
  bool addVehicle();
  bool profilePhoto();
  bool legalAgreements();
  bool bankDetails();

  /// "Reply": the Instant Support chat, where the message also is.
  bool openSupportChat();
}

/// Shows the driver's unresolved staff messages one at a time, oldest
/// first, as a pop-up — on app start / resume (once a signed-in screen has
/// attached a [StaffMessageNavigator]) and when a `staff_message` push
/// arrives. Never over a ride: while [isBusy] the pop-up waits for the trip
/// to end. Network failures are silent.
///
/// "Later" hides that message until the app is next opened (a cold start,
/// or back from [snoozeResetAfter] in the background) and the next message
/// shows. After "Reply" or the action the driver is somewhere else, so any
/// further message waits for the next check (resume, push, screen open).
class StaffMessages with WidgetsBindingObserver {
  StaffMessages({
    StaffMessagesApi? api,
    Future<StaffMessageChoice?> Function(StaffMessage m)? present,
    bool Function()? isBusy,
    DateTime Function()? clock,
  }) : api = api ?? StaffMessagesApi(),
       present = present ?? StaffMessagePopup.show,
       isBusy = isBusy ?? (() => LostItemPush.isBusy()),
       _now = clock ?? DateTime.now;

  static StaffMessages I = StaffMessages();

  /// The push's `type`.
  static const pushKind = 'staff_message';

  static bool isPushKind(String kind) => kind == pushKind;

  StaffMessagesApi api;
  Future<StaffMessageChoice?> Function(StaffMessage m) present;
  bool Function() isBusy;
  final DateTime Function() _now;

  /// How often a pop-up held back by a ride checks whether it is over.
  Duration deferPoll = const Duration(seconds: 5);

  /// Resume checks closer together than this are skipped.
  Duration resumeMinInterval = const Duration(seconds: 30);

  /// Back from at least this long in the background counts as a new app
  /// open: messages put off with Later come back.
  Duration snoozeResetAfter = const Duration(minutes: 30);

  final List<StaffMessageNavigator> _navigators = [];
  final Set<String> _snoozed = {};
  List<StaffMessage> _queue = const [];
  bool _fetching = false;
  bool _refetch = false;
  bool _showing = false;
  String? _showingId;
  Timer? _deferTimer;
  DateTime? _lastCheck;
  DateTime? _pausedAt;
  bool _observing = false;

  StaffMessageNavigator? get navigator => _navigators.lastOrNull;
  bool get isShowing => _showing;
  bool get hasDeferred => _deferTimer != null;

  /// A signed-in screen came up: its buttons are used until it [detach]es
  /// (the latest attached wins), and checks start.
  void attach(StaffMessageNavigator nav) {
    _navigators
      ..remove(nav)
      ..add(nav);
    if (!_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
    }
  }

  void detach(StaffMessageNavigator nav) {
    _navigators.remove(nav);
    if (_navigators.isEmpty) {
      _deferTimer?.cancel();
      _deferTimer = null;
    }
  }

  @visibleForTesting
  void resetForTest() {
    _navigators.clear();
    _snoozed.clear();
    _queue = const [];
    _fetching = false;
    _refetch = false;
    _showing = false;
    _showingId = null;
    _deferTimer?.cancel();
    _deferTimer = null;
    _lastCheck = null;
    _pausedAt = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = _now();
      return;
    }
    if (state != AppLifecycleState.resumed) return;
    final pausedAt = _pausedAt;
    _pausedAt = null;
    if (pausedAt != null && _now().difference(pausedAt) >= snoozeResetAfter) {
      _snoozed.clear();
    }
    final last = _lastCheck;
    if (last != null && _now().difference(last) < resumeMinInterval) return;
    unawaited(check());
  }

  /// A `staff_message` push (any delivery path, or its bell row): read the
  /// messages and show the oldest. True: the push is consumed (no generic
  /// snackbar on top of the pop-up).
  bool onPush() {
    unawaited(check());
    return true;
  }

  /// Reads the unresolved messages and shows the oldest one not put off.
  Future<void> check() async {
    if (navigator == null) return;
    if (_fetching) {
      _refetch = true;
      return;
    }
    _fetching = true;
    try {
      do {
        _refetch = false;
        _lastCheck = _now();
        final items = await api.fetch();
        if (items != null) {
          _queue = [
            for (final m in items)
              if (!_snoozed.contains(m.id) && m.id != _showingId) m,
          ];
        }
      } while (_refetch);
    } finally {
      _fetching = false;
    }
    await _showNext();
  }

  Future<void> _showNext() async {
    if (_showing || _queue.isEmpty || navigator == null) return;
    if (isBusy()) {
      _defer();
      return;
    }
    final m = _queue.first;
    _queue = _queue.sublist(1);
    _showing = true;
    _showingId = m.id;
    unawaited(api.ack(m.id, StaffAck.shown));
    StaffMessageChoice? choice;
    try {
      choice = await present(m);
    } catch (_) {
      choice = null;
    } finally {
      _showing = false;
      _showingId = null;
    }
    await resolve(m, choice ?? StaffMessageChoice.later);
  }

  /// Acks what the driver chose and goes where it leads.
  @visibleForTesting
  Future<void> resolve(StaffMessage m, StaffMessageChoice choice) async {
    switch (choice) {
      case StaffMessageChoice.later:
        _snoozed.add(m.id);
        unawaited(api.ack(m.id, StaffAck.later));
        await _showNext();
      case StaffMessageChoice.reply:
        unawaited(api.ack(m.id, StaffAck.reply));
        navigator?.openSupportChat();
      case StaffMessageChoice.action:
        unawaited(api.ack(m.id, StaffAck.action));
        final nav = navigator;
        if (nav != null) route(m.action, nav);
    }
  }

  /// Opens what [action] points at; anything that can't be opened from
  /// where the driver is opens Documents instead. False when nothing
  /// opened.
  static bool route(StaffMessageAction? action, StaffMessageNavigator nav) {
    if (action == null) return false;
    final key = action.key;
    final opened = switch (action.type) {
      StaffActionType.uploadDocument =>
        key != null && nav.openDocument(key, vehicleId: action.vehicleId),
      StaffActionType.openDocuments => nav.openDocuments(),
      StaffActionType.addVehicle => nav.addVehicle(),
      StaffActionType.profilePhoto => nav.profilePhoto(),
      StaffActionType.legalAgreements => nav.legalAgreements(),
      StaffActionType.bankDetails => nav.bankDetails(),
    };
    if (opened) return true;
    if (action.type == StaffActionType.openDocuments) return false;
    return nav.openDocuments();
  }

  /// Held back by a ride: try again every [deferPoll] until it is over.
  void _defer() {
    _deferTimer ??= Timer.periodic(deferPoll, (_) => flushDeferred());
  }

  /// The ride is over: show what was waiting. True when it showed.
  bool flushDeferred() {
    if (_deferTimer == null || isBusy()) return false;
    _deferTimer?.cancel();
    _deferTimer = null;
    unawaited(_showNext());
    return true;
  }
}
