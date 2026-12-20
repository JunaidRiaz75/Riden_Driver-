import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/map/map_types.dart' show LatLng;
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/models/driver_sos.dart';
import 'package:riden_driver_app/services/driver_sos_api.dart';
import 'package:riden_driver_app/services/driver_sos_pending.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/utils/emergency_number.dart';
import 'package:riden_driver_app/utils/timer_factory.dart';
import 'package:url_launcher/url_launcher.dart';

/// Where the driver's SOS is.
enum SosPhase {
  /// Nothing on screen.
  idle,

  /// The 3 s countdown: Cancel, or pick "+ call 911" / "silent".
  countdown,

  /// First attempt in flight.
  sending,

  /// The last attempt failed; the next one is scheduled.
  retrying,

  /// Riden has it (OPEN).
  alerted,

  /// A dispatcher acknowledged it.
  acknowledged,

  /// An older server took it through the legacy calls: nothing to follow.
  legacyAlerted,

  /// Resolved (by Riden, or cancelled as a false alarm); dismisses shortly.
  closed,
}

typedef SosLocate = Future<SosFix?> Function({required bool fresh});
typedef SosDialer = Future<bool> Function(String number);

/// The driver SOS flow (DESIGN.md §5): countdown → send (awaited, retried,
/// legacy fallback) → dial the emergency number only once Riden has the alert
/// (or after [dialCap]) → follow the incident (location every
/// `location_interval_s`, a 15 s poll, cancel / I'm safe) → closed.
///
/// One instance for the app ([I]); the SOS layer above the navigator renders
/// whatever it says. Logs ids only.
class DriverSos extends ChangeNotifier with WidgetsBindingObserver {
  DriverSos({
    DriverSosApi? api,
    TimerFactory? timers,
    DateTime Function()? clock,
    SosLocate? locate,
    Future<String> Function()? emergencyNumber,
    SosDialer? dialer,
    String? Function()? currentRideId,
    bool Function()? signedIn,
    SosPendingStore? pendingStore,
    bool observeLifecycle = true,
  })  : _observeLifecycle = observeLifecycle,
        _store = pendingStore ?? PrefsSosPendingStore(),
        _api = api ?? DriverSosApi(),
        _timer = timers ?? Timer.new,
        _clock = clock ?? DateTime.now,
        _locate = locate ?? _defaultLocate,
        _emergencyNumber = emergencyNumber ?? EmergencyNumber.resolve,
        _dialer = dialer ?? _defaultDial,
        _currentRideId = currentRideId ?? _defaultRideId,
        _signedIn = signedIn ?? _defaultSignedIn;

  static DriverSos? _instance;
  static DriverSos get I => _instance ??= DriverSos()..attachLifecycle();

  @visibleForTesting
  static set instance(DriverSos? value) => _instance = value;

  static const int countdownSeconds = 3;
  static const Duration dialCap = Duration(seconds: 4);
  static const Duration pollEvery = Duration(seconds: 15);
  static const Duration closeAfter = Duration(seconds: 4);

  /// The longest a retry waits for a fresh fix before it goes with the last.
  static const Duration retryLocateCap = Duration(seconds: 4);

  /// Waits before the 2nd, 3rd, 4th attempt; every later one waits the last.
  static const List<Duration> retryDelays = [
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 5),
    Duration(seconds: 10),
  ];

  /// The longest a cancel countdown can show, whatever the clocks say.
  static const int defaultCancelWindowS = 60;

  static const String safeCopy =
      "We'll let the safety team know — they may call you to confirm.";

  final bool _observeLifecycle;
  final DriverSosApi _api;
  final TimerFactory _timer;
  final DateTime Function() _clock;
  final SosLocate _locate;
  final Future<String> Function() _emergencyNumber;
  final SosDialer _dialer;
  final String? Function() _currentRideId;
  final bool Function() _signedIn;
  final SosPendingStore _store;

  // ── state the screens read ───────────────────────────────────────────

  SosPhase _phase = SosPhase.idle;
  SosPhase get phase => _phase;

  SosSource _source = SosSource.appButton;
  SosSource get source => _source;

  bool _call911 = true;

  /// The countdown's choice: true = "Alert Riden + call 911" (the default).
  bool get call911 => _call911;

  int _countdownLeft = countdownSeconds;
  int get countdownLeft => _countdownLeft;

  DriverSosView? _incident;
  DriverSosView? get incident => _incident;

  bool _cancelWindowPassed = false;
  DateTime? _cancelDeadline;

  bool _safeSent = false;
  bool get safeSent => _safeSent;

  bool _busy = false;

  /// A cancel / safe call is in flight.
  bool get busy => _busy;

  bool _minimized = false;
  bool get minimized => _minimized;

  String _notice = '';

  /// One short line under the buttons ("Couldn't reach Riden — try again").
  String get notice => _notice;

  String _closedMessage = '';

  String _number = EmergencyNumber.lastKnown ?? '911';

  /// The country's emergency number (911 in Canada, 000 in Australia).
  /// Shown before it is known as the last number resolved on this device.
  String get emergencyNumber => _number;

  bool _dialed = false;
  bool get dialed => _dialed;

  int _attempts = 0;

  /// Send attempts made for this SOS.
  int get attempts => _attempts;

  bool get isOpen => _phase != SosPhase.idle;
  bool get isActive => isOpen && _phase != SosPhase.countdown;
  bool get isLegacy => _phase == SosPhase.legacyAlerted;
  bool get hasIncident => _incident != null && isActive && _phase != SosPhase.closed;

  /// True while location posts and the 15 s poll run.
  bool get following => _locationTimer != null || _pollTimer != null;

  String get statusLine {
    switch (_phase) {
      case SosPhase.idle:
      case SosPhase.countdown:
        return '';
      case SosPhase.sending:
        return 'Sending…';
      case SosPhase.retrying:
        return 'Not sent — retrying';
      case SosPhase.alerted:
      case SosPhase.legacyAlerted:
        return 'Riden safety team alerted';
      case SosPhase.acknowledged:
        return 'A Riden safety agent is on it';
      case SosPhase.closed:
        return _closedMessage;
    }
  }

  /// Whole seconds left to cancel as a false alarm; 0 once it has passed.
  int cancelSecondsLeft([DateTime? now]) {
    final until = _cancelDeadline;
    if (until == null) return 0;
    final left = until.difference(now ?? _clock()).inMilliseconds;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  /// "Cancel — false alarm" is offered (else "I'm safe").
  bool canCancel([DateTime? now]) {
    final inc = _incident;
    if (inc == null || isLegacy || !hasIncident) return false;
    if (_cancelWindowPassed || !inc.canCancel || inc.isResolved) return false;
    return cancelSecondsLeft(now) > 0;
  }

  // ── private machinery ────────────────────────────────────────────────

  int _gen = 0;
  bool _foreground = true;
  bool _observing = false;
  final Set<int> _abortedGens = {};
  bool _legacyServer = false;
  bool _sendInFlight = false;
  bool _pendingCallLog = false;
  Future<SosFix?>? _fixFuture;

  /// The last fix an attempt had: the fallback when a fresh one fails.
  SosFix? _lastFix;

  /// The ride of a resumed SOS (the app was killed before delivery).
  String? _resumedRideId;

  /// The pending SOS on disk for this generation (P8-5).
  String? _pendingId;

  /// Incidents of stopped presses still to be withdrawn, held while a newer
  /// SOS is being sent: the server may merge both presses into one incident,
  /// and the live SOS must never be cancelled (P8-3).
  final Set<String> _deferredWithdrawals = {};

  /// Store writes run one after another, in call order.
  Future<void> _storeOp = Future.value();
  Future<String>? _numberFuture;
  Timer? _countdownTimer;
  Timer? _retryTimer;
  Timer? _dialTimer;
  Timer? _locationTimer;
  Timer? _pollTimer;
  Timer? _closeTimer;
  Timer? _callLogRetry;

  /// Restores and pauses the follow-up with the app (foreground only).
  void attachLifecycle() {
    if (_observing || !_observeLifecycle) return;
    try {
      final binding = WidgetsBinding.instance;
      binding.addObserver(this);
      _observing = true;
      final now = binding.lifecycleState;
      if (now != null) _foreground = now == AppLifecycleState.resumed;
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      if (hasIncident) {
        unawaited(refresh());
        _scheduleLocation(immediate: true);
        _schedulePoll();
      } else if (_phase == SosPhase.idle) {
        unawaited(restore());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      // Location goes out only while the app is in front (DESIGN.md §5.4);
      // the alert itself keeps retrying.
      _cancel(_locationTimer);
      _locationTimer = null;
      _cancel(_pollTimer);
      _pollTimer = null;
    }
  }

  void _set(void Function() change) {
    change();
    notifyListeners();
  }

  static void _cancel(Timer? t) => t?.cancel();

  void _stopAllTimers() {
    for (final t in [
      _countdownTimer,
      _retryTimer,
      _dialTimer,
      _locationTimer,
      _pollTimer,
      _closeTimer,
      _callLogRetry,
    ]) {
      _cancel(t);
    }
    _countdownTimer = null;
    _retryTimer = null;
    _dialTimer = null;
    _locationTimer = null;
    _pollTimer = null;
    _closeTimer = null;
    _callLogRetry = null;
  }

  void _resetFields() {
    _incident = null;
    _cancelWindowPassed = false;
    _cancelDeadline = null;
    _safeSent = false;
    _busy = false;
    _minimized = false;
    _notice = '';
    _closedMessage = '';
    _dialed = false;
    _attempts = 0;
    _pendingCallLog = false;
    _sendInFlight = false;
    _fixFuture = null;
    _lastFix = null;
    _resumedRideId = null;
    _pendingId = null;
  }

  // ── countdown ────────────────────────────────────────────────────────

  /// The SOS button (tap or 1 s press), Menu › Support › Call 911, or the
  /// car's "Emergency — alert Riden". The car is always silent: nothing
  /// dials from the car screen.
  void begin({required SosSource source, bool silent = false}) {
    if (_phase != SosPhase.idle) {
      // Already up: bring it to the front rather than start a second one.
      if (_minimized) _set(() => _minimized = false);
      return;
    }
    attachLifecycle();
    _gen++;
    _stopAllTimers();
    _resetFields();
    _source = source;
    _call911 = !(silent || source.isCar);
    _countdownLeft = countdownSeconds;
    _phase = SosPhase.countdown;
    // Start the slow parts now so the alert goes out the moment the countdown
    // ends: a fresh fix, and the country's emergency number.
    _fixFuture = _safeLocate(fresh: true);
    _numberFuture = _detectNumber();
    debugPrint('[sos] countdown started (source=${source.wire})');
    notifyListeners();
    _tickCountdown(_gen);
  }

  void _tickCountdown(int gen) {
    _countdownTimer = _timer(const Duration(seconds: 1), () {
      if (gen != _gen || _phase != SosPhase.countdown) return;
      _countdownLeft -= 1;
      if (_countdownLeft <= 0) {
        _startSending();
      } else {
        notifyListeners();
        _tickCountdown(gen);
      }
    });
  }

  /// The countdown's choice between "+ call 911" and "silent".
  void chooseCall911(bool value) {
    if (_phase != SosPhase.countdown || _source.isCar) return;
    _set(() => _call911 = value);
  }

  /// Skips what is left of the countdown.
  void sendNow() {
    if (_phase == SosPhase.countdown) _startSending();
  }

  /// Cancel on the countdown: nothing was sent.
  void cancelCountdown() {
    if (_phase != SosPhase.countdown) return;
    debugPrint('[sos] countdown cancelled');
    _goIdle();
  }

  // ── sending ──────────────────────────────────────────────────────────

  void _startSending() {
    _cancel(_countdownTimer);
    _countdownTimer = null;
    _countdownLeft = 0;
    _phase = SosPhase.sending;
    notifyListeners();
    _persistPending();
    if (_call911) {
      final gen = _gen;
      // Riden first, but never hold the call back for long.
      _dialTimer = _timer(dialCap, () {
        if (gen == _gen && !_dialed) unawaited(_dial(auto: true));
      });
    }
    unawaited(_attempt(_gen));
  }

  Future<void> _attempt(int gen) async {
    if (_sendInFlight) return;
    _sendInFlight = true;
    _attempts++;
    final attempt = _attempts;
    final fix = await _fixForAttempt(attempt);
    final rideId = _rideIdForSend() ?? _resumedRideId;
    bool told = false;
    DriverSosView? view;
    var legacy = _legacyServer;
    try {
      if (!legacy) {
        final r = await _api.create(rideId: rideId, fix: fix, source: _source);
        if (r.ok) {
          told = true;
          view = r.view;
        } else if (r.status == SosApiStatus.legacyServer) {
          legacy = true;
          _legacyServer = true;
          debugPrint('[sos] older server: using the legacy SOS calls');
        }
      }
      if (legacy) {
        told = await _api.legacyReport(rideId: rideId, fix: fix);
      }
    } catch (_) {
      told = false;
    }
    // A newer generation may have its own attempt in flight by now.
    if (gen == _gen) _sendInFlight = false;

    if (gen != _gen) {
      // The driver stopped it while this attempt was in flight: take the
      // alert straight back (best effort). A sign-out does not do this.
      if (_abortedGens.contains(gen) && told && view != null) {
        _withdraw(view.id);
      }
      return;
    }
    if (!told) {
      debugPrint('[sos] attempt $attempt not delivered; retrying');
      final delay = retryDelays[(attempt - 1).clamp(0, retryDelays.length - 1)];
      _set(() => _phase = SosPhase.retrying);
      _retryTimer = _timer(delay, () {
        if (gen == _gen && (_phase == SosPhase.retrying || _phase == SosPhase.sending)) {
          _set(() => _phase = SosPhase.sending);
          unawaited(_attempt(gen));
        }
      });
      return;
    }

    _cancel(_retryTimer);
    _retryTimer = null;
    _clearPending();
    _deferredWithdrawals.remove(view?.id);
    _flushWithdrawals();
    if (view == null) {
      debugPrint('[sos] alert delivered (legacy)');
      _set(() => _phase = SosPhase.legacyAlerted);
    } else {
      debugPrint('[sos] alert delivered incident=${view.id}');
      _applyView(view, notify: false);
      notifyListeners();
      _scheduleLocation(immediate: false);
      _schedulePoll();
      if (_pendingCallLog) unawaited(_logCall());
    }
    if (_call911 && !_dialed) unawaited(_dial(auto: true));
  }

  /// The countdown's fix for the first attempt; a fresh one for every retry
  /// (the car may have moved), falling back to the last one we had.
  Future<SosFix?> _fixForAttempt(int attempt) async {
    final countdownFix = _fixFuture;
    SosFix? fix;
    if (attempt == 1 && countdownFix != null) {
      fix = await countdownFix;
    } else {
      try {
        fix = await _safeLocate(fresh: true)
            .timeout(retryLocateCap, onTimeout: () => null);
      } catch (_) {
        fix = null;
      }
    }
    if (fix != null && fix.hasValidPosition) _lastFix = fix;
    return (fix != null && fix.hasValidPosition) ? fix : _lastFix;
  }

  // ── withdrawals (P8-3) ───────────────────────────────────────────────

  /// Takes back a stopped press's incident — unless the live SOS follows that
  /// same incident (the server merged both presses), and not while a newer
  /// SOS is still being sent (it may turn out to be the same incident).
  void _withdraw(String id) {
    if (_incident?.id == id && hasIncident) {
      debugPrint('[sos] alert $id not withdrawn: the live SOS follows it');
      return;
    }
    if (_phase == SosPhase.countdown ||
        _phase == SosPhase.sending ||
        _phase == SosPhase.retrying) {
      _deferredWithdrawals.add(id);
      return;
    }
    debugPrint('[sos] alert $id withdrawn (stopped while sending)');
    unawaited(_api.cancel(id));
  }

  /// Sends the held withdrawals once nothing newer can follow them.
  void _flushWithdrawals() {
    if (_deferredWithdrawals.isEmpty) return;
    final ids = _deferredWithdrawals.toList();
    _deferredWithdrawals.clear();
    for (final id in ids) {
      if (_incident?.id == id && hasIncident) continue;
      debugPrint('[sos] alert $id withdrawn (stopped while sending)');
      unawaited(_api.cancel(id));
    }
  }

  // ── pending SOS on disk (P8-5) ───────────────────────────────────────

  void _queueStore(Future<void> Function() op) {
    _storeOp = _storeOp.then((_) => op()).catchError((Object _) {});
  }

  void _persistPending() {
    final id = 'sos-${_clock().microsecondsSinceEpoch}-$_gen';
    _pendingId = id;
    final source = _source.wire;
    final ride = _rideIdForSend() ?? _resumedRideId;
    final createdAt = _clock().toUtc();
    final fixFuture = _fixFuture;
    _queueStore(() async {
      SosFix? fix;
      try {
        fix = await fixFuture;
      } catch (_) {}
      if (_pendingId != id) return; // delivered or stopped meanwhile
      final ok = fix != null && fix.hasValidPosition;
      await _store.save(PendingSos(
        id: id,
        createdAt: createdAt,
        rideId: ride,
        source: source,
        latitude: ok ? fix.latitude : null,
        longitude: ok ? fix.longitude : null,
      ));
    });
  }

  void _clearPending() {
    _pendingId = null;
    _queueStore(_store.clear);
  }

  /// Waits for the queued store writes (tests).
  @visibleForTesting
  Future<void> get storeIdle => _storeOp;

  /// Resumes a pending SOS that never reached Riden: the countdown is not
  /// shown again and nothing dials (the driver already chose at the time).
  void _resumePending(PendingSos p) {
    _gen++;
    _stopAllTimers();
    _resetFields();
    _source = SosSource.values.firstWhere((s) => s.wire == p.source,
        orElse: () => SosSource.appButton);
    _call911 = false;
    _dialed = true;
    _resumedRideId = p.rideId;
    final lat = p.latitude;
    final lng = p.longitude;
    if (lat != null && lng != null) {
      _lastFix = SosFix(latitude: lat, longitude: lng);
    }
    _pendingId = p.id;
    _countdownLeft = 0;
    _phase = SosPhase.sending;
    debugPrint('[sos] resuming undelivered SOS ${p.id}');
    notifyListeners();
    unawaited(_attempt(_gen));
  }

  String? _rideIdForSend() {
    try {
      final id = _currentRideId();
      if (id == null || id.isEmpty || id == '0') return null;
      return id;
    } catch (_) {
      return null;
    }
  }

  /// Takes the server's view of the incident.
  void _applyView(DriverSosView view, {bool notify = true}) {
    _incident = view;
    if (view.isResolved) {
      _closeWith(view.resolution == 'false_alarm' ? 'Alert cancelled' : 'Closed by Riden safety team');
      return;
    }
    _phase = view.acknowledged ? SosPhase.acknowledged : SosPhase.alerted;
    if (view.markedSafe) _safeSent = true;
    if (!view.canCancel) {
      _cancelDeadline = null;
    } else {
      final now = _clock();
      var left = view.cancelUntil == null
          ? defaultCancelWindowS * 1000
          : view.cancelUntil!.difference(now).inMilliseconds;
      // A phone clock behind the server's must not stretch the window.
      left = left.clamp(0, defaultCancelWindowS * 1000);
      final candidate = now.add(Duration(milliseconds: left));
      final current = _cancelDeadline;
      _cancelDeadline =
          (current == null || candidate.isBefore(current)) ? candidate : current;
    }
    if (notify) notifyListeners();
  }

  // ── 911 ──────────────────────────────────────────────────────────────

  /// "Call 911" on the SOS screen.
  Future<void> callEmergency() => _dial(auto: false);

  Future<void> _dial({required bool auto}) async {
    _cancel(_dialTimer);
    _dialTimer = null;
    _dialed = true;
    final number = await (_numberFuture ?? _detectNumber());
    _number = number;
    final opened = await _safeDial(number);
    if (!opened) {
      _set(() => _notice = "Couldn't open the dialer. Please dial $number.");
      return;
    }
    debugPrint('[sos] dialer opened (${auto ? 'auto' : 'button'})');
    _pendingCallLog = true;
    if (hasIncident) await _logCall();
  }

  Future<void> _logCall() async {
    final inc = _incident;
    if (inc == null || isLegacy) return;
    _pendingCallLog = false;
    final at = _clock();
    final r = await _api.emergencyCall(inc.id, _number, at);
    if (r.ok) return;
    // Best effort: one more try a moment later.
    final gen = _gen;
    _callLogRetry = _timer(const Duration(seconds: 2), () {
      if (gen == _gen) unawaited(_api.emergencyCall(inc.id, _number, at));
    });
  }

  Future<String> _detectNumber() async {
    try {
      final n = await _emergencyNumber();
      if (n.isNotEmpty && n != _number) _set(() => _number = n);
    } catch (_) {}
    return _number;
  }

  Future<bool> _safeDial(String number) async {
    try {
      return await _dialer(number);
    } catch (_) {
      return false;
    }
  }

  // ── following the incident ───────────────────────────────────────────

  void _scheduleLocation({required bool immediate}) {
    final inc = _incident;
    if (inc == null || !hasIncident || isLegacy || !_foreground) return;
    _cancel(_locationTimer);
    final gen = _gen;
    final every = Duration(seconds: inc.locationIntervalS.clamp(3, 60));
    _locationTimer = _timer(immediate ? Duration.zero : every, () {
      if (gen != _gen) return;
      unawaited(_sendLocation(gen));
    });
  }

  Future<void> _sendLocation(int gen) async {
    final inc = _incident;
    if (inc == null || !hasIncident) return;
    final fix = await _safeLocate(fresh: false);
    if (gen != _gen || !hasIncident) return;
    if (fix != null) {
      final r = await _api.location(inc.id, fix);
      if (gen != _gen || !hasIncident) return;
      if (r.ok) {
        final body = r.body ?? const {};
        final status = body['status']?.toString().toLowerCase();
        if (status == 'resolved') {
          _closeWith('Closed by Riden safety team');
          return;
        }
        final ack = body['acknowledged'] == true || status == 'acknowledged';
        final assigned = body['assigned'] == true;
        if (ack != inc.acknowledged || assigned != inc.assigned) {
          _applyView(inc.copyWith(
              acknowledged: ack || inc.acknowledged,
              assigned: assigned || inc.assigned,
              status: status ?? inc.status));
        }
      } else if (r.status == SosApiStatus.conflict) {
        // 409: resolved on the server.
        await refresh();
        if (gen != _gen || !hasIncident) return;
      }
    }
    if (_foreground) _scheduleLocation(immediate: false);
  }

  void _schedulePoll() {
    if (!hasIncident || isLegacy || !_foreground) return;
    _cancel(_pollTimer);
    final gen = _gen;
    _pollTimer = _timer(pollEvery, () async {
      if (gen != _gen) return;
      await refresh();
      if (gen == _gen && _foreground) _schedulePoll();
    });
  }

  /// GET /driver/sos/active for the incident on screen (the poll, the
  /// `sos_followup` push, back from the background).
  Future<void> refresh() async {
    if (!hasIncident) return;
    final gen = _gen;
    final had = _incident!;
    final r = await _api.active();
    if (gen != _gen || !hasIncident) return;
    if (!r.ok) return;
    final view = r.view;
    if (view == null || view.id != had.id) {
      // No open incident any more: Riden closed this one.
      _closeWith('Closed by Riden safety team');
      return;
    }
    _applyView(view);
  }

  /// On app start / back in the foreground: put an open incident (from this
  /// or another session) back on screen.
  Future<bool> restore() async {
    if (_phase != SosPhase.idle) return false;
    try {
      if (!_signedIn()) return false;
    } catch (_) {
      return false;
    }
    attachLifecycle();
    final gen = _gen;
    // An SOS the app was killed before delivering comes first (P8-5).
    final pending = await _store.load();
    if (gen != _gen || _phase != SosPhase.idle) return false;
    if (pending != null) {
      if (pending.isFresh(_clock())) {
        _resumePending(pending);
        return true;
      }
      _queueStore(_store.clear);
    }
    final r = await _api.active();
    if (gen != _gen || _phase != SosPhase.idle) return false;
    if (_legacyServer) return false;
    if (r.status == SosApiStatus.legacyServer) {
      _legacyServer = true;
      return false;
    }
    final view = r.view;
    if (!r.ok || view == null || view.isResolved) return false;
    _gen++;
    _resetFields();
    _source = SosSource.appButton;
    _call911 = false;
    _dialed = true; // never auto-dial a restored incident
    _applyView(view, notify: false);
    _deferredWithdrawals.remove(view.id);
    debugPrint('[sos] restored open incident=${view.id}');
    notifyListeners();
    _scheduleLocation(immediate: true);
    _schedulePoll();
    return true;
  }

  /// A `sos_followup` push. True when an SOS screen was there to refresh.
  bool onFollowup() {
    if (hasIncident) {
      unawaited(refresh());
      return true;
    }
    if (_phase == SosPhase.idle) unawaited(restore());
    return false;
  }

  // ── driver actions ───────────────────────────────────────────────────

  /// "Cancel — false alarm". Before Riden has it: stop sending. After: the
  /// server decides — inside the window it resolves as a false alarm; after
  /// it (409 SOS_CANCEL_WINDOW_PASSED) the screen offers "I'm safe".
  Future<void> cancelAlert() async {
    if (_phase == SosPhase.sending || _phase == SosPhase.retrying) {
      _abortedGens.add(_gen);
      debugPrint('[sos] stopped before it was delivered');
      _goIdle();
      return;
    }
    final inc = _incident;
    if (inc == null || !hasIncident || _busy) return;
    _set(() {
      _busy = true;
      _notice = '';
    });
    final gen = _gen;
    final r = await _api.cancel(inc.id);
    if (gen != _gen) return;
    _busy = false;
    if (r.ok) {
      debugPrint('[sos] incident ${inc.id} cancelled as a false alarm');
      _incident = inc.copyWith(status: 'resolved', resolution: 'false_alarm');
      _closeWith('Alert cancelled');
      return;
    }
    if (r.status == SosApiStatus.conflict) {
      if (r.code == 'SOS_CANCEL_WINDOW_PASSED') {
        _set(() {
          _cancelWindowPassed = true;
          _cancelDeadline = null;
          _notice = "It's too late to cancel. Tap I'm safe to let the team know.";
        });
      } else {
        notifyListeners();
        await refresh();
      }
      return;
    }
    _set(() => _notice = "Couldn't reach Riden. Please try again.");
  }

  /// "I'm safe": recorded for the safety team; the incident stays open until
  /// a dispatcher closes it.
  Future<void> markSafe() async {
    final inc = _incident;
    if (inc == null || !hasIncident || _busy) return;
    _set(() {
      _busy = true;
      _notice = '';
    });
    final gen = _gen;
    final r = await _api.safe(inc.id);
    if (gen != _gen) return;
    _busy = false;
    if (r.ok) {
      debugPrint('[sos] incident ${inc.id} marked safe by the driver');
      _safeSent = true;
      _notice = safeCopy;
      final view = r.view;
      if (view != null) {
        _applyView(view);
      } else {
        notifyListeners();
      }
      return;
    }
    if (r.status == SosApiStatus.conflict) {
      notifyListeners();
      await refresh();
      return;
    }
    _set(() => _notice = "Couldn't reach Riden. Please try again.");
  }

  void minimize() {
    if (isActive && !_minimized) _set(() => _minimized = true);
  }

  void expand() {
    if (_minimized) _set(() => _minimized = false);
  }

  /// Closes a legacy or closed screen.
  void dismiss() {
    if (_phase == SosPhase.legacyAlerted || _phase == SosPhase.closed) _goIdle();
  }

  /// Sign-out: every timer stops and the screen goes. The incident itself
  /// stays open for the safety team.
  void endSession() {
    _legacyServer = false;
    // Another driver may sign in next: an undelivered SOS is not theirs.
    _clearPending();
    if (_phase == SosPhase.idle && !following) return;
    _goIdle();
  }

  void _closeWith(String message) {
    final gen = ++_gen;
    _stopAllTimers();
    _phase = SosPhase.closed;
    _closedMessage = message;
    _minimized = false;
    _busy = false;
    _notice = '';
    notifyListeners();
    _closeTimer = _timer(closeAfter, () {
      if (gen == _gen && _phase == SosPhase.closed) _goIdle();
    });
  }

  void _goIdle() {
    final hadPending = _pendingId != null;
    _gen++;
    _stopAllTimers();
    _resetFields();
    if (hadPending) _clearPending();
    _phase = SosPhase.idle;
    _countdownLeft = countdownSeconds;
    _flushWithdrawals();
    notifyListeners();
  }

  // ── defaults (production) ────────────────────────────────────────────

  Future<SosFix?> _safeLocate({required bool fresh}) async {
    try {
      return await _locate(fresh: fresh);
    } catch (_) {
      return null;
    }
  }

  static SosFix _fromPosition(Position p) => SosFix(
        latitude: p.latitude,
        longitude: p.longitude,
        accuracyM: p.accuracy,
        speedKmh: p.speed >= 0 ? p.speed * 3.6 : null,
        heading: p.heading >= 0 ? p.heading : null,
        at: p.timestamp,
      );

  /// The on-duty stream's fix when it is recent (that stream is shared — no
  /// second one is opened); otherwise one `getCurrentPosition` capped at 3 s;
  /// otherwise whatever was last known.
  static Future<SosFix?> _defaultLocate({required bool fresh}) async {
    Position? cached;
    var streaming = false;
    if (Get.isRegistered<LocationController>()) {
      final lc = Get.find<LocationController>();
      cached = lc.currentPosition;
      streaming = lc.isStreaming;
    }
    final age = cached == null ? null : DateTime.now().difference(cached.timestamp);
    final recent = age != null && age < Duration(seconds: fresh ? 5 : 15);
    if (cached != null && (recent || (!fresh && streaming))) {
      return _fromPosition(cached);
    }
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 3),
        ),
      ).timeout(const Duration(seconds: 3));
      return _fromPosition(p);
    } catch (_) {}
    if (cached != null) return _fromPosition(cached);
    return fixFromCache(MapCacheService().cachedLocation);
  }

  /// The last resort: the map's cached point, or no position at all (the
  /// server then uses the last position it has for the driver).
  @visibleForTesting
  static SosFix? fixFromCache(LatLng? last) {
    if (last == null) return null;
    final fix = SosFix(latitude: last.latitude, longitude: last.longitude);
    return fix.hasValidPosition ? fix : null;
  }

  static Future<bool> _defaultDial(String number) =>
      launchUrl(Uri(scheme: 'tel', path: number));

  /// The ride on screen, unless it is still just an offer.
  static String? _defaultRideId() {
    if (!Get.isRegistered<BookingController>()) return null;
    final b = Get.find<BookingController>().currentBooking;
    if (b == null || b.isOpenRequest) return null;
    return b.stringId ?? b.id.toString();
  }

  static bool _defaultSignedIn() {
    if (!Get.isRegistered<AuthController>()) return false;
    final a = Get.find<AuthController>();
    return a.isLoggedIn.value && a.token.value.isNotEmpty;
  }

  /// The car surface this build talks to.
  static SosSource get carSource {
    try {
      return Platform.isIOS ? SosSource.carplay : SosSource.androidAuto;
    } catch (_) {
      return SosSource.androidAuto;
    }
  }
}
