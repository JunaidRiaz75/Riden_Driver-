import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/utils/timer_factory.dart';

/// Can this phone reach the Riden server right now?
enum LinkState { online, offline }

/// True when the server answered at all (any HTTP status counts).
typedef ReachabilityProbe = Future<bool> Function();

/// Watches the network for the offline layer (design preview, screen 04).
///
/// Two signals, because a phone can show Wi-Fi with no internet behind it:
///
///  * the OS connectivity state (connectivity_plus): no transport at all means
///    offline straight away;
///  * server reachability: when a transport exists, or a request just failed,
///    a small probe confirms the API really answers. A failed probe means
///    offline.
///
/// While offline it probes every [retryEvery] until the server answers, then
/// flips back to [LinkState.online]. Listeners (the banner, the action queue)
/// follow the notifier.
class ConnectionMonitor extends ChangeNotifier {
  ConnectionMonitor({
    Stream<List<ConnectivityResult>>? changes,
    Future<List<ConnectivityResult>> Function()? current,
    ReachabilityProbe? probe,
    TimerFactory? timer,
    this.isWeb = kIsWeb,
    this.retryEvery = const Duration(seconds: 5),
  }) : _changes = changes,
       _current = current,
       _probe = probe ?? _defaultProbe,
       _timer = timer ?? Timer.new;

  /// The app's monitor.
  static final ConnectionMonitor I = ConnectionMonitor();

  final Stream<List<ConnectivityResult>>? _changes;
  final Future<List<ConnectivityResult>> Function()? _current;
  final ReachabilityProbe _probe;
  final TimerFactory _timer;
  final bool isWeb;
  final Duration retryEvery;

  LinkState _state = LinkState.online;
  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _retry;
  Future<bool>? _probeInFlight;
  bool _started = false;

  LinkState get state => _state;
  bool get isOffline => _state == LinkState.offline;

  /// Begins watching. Safe to call again.
  void start() {
    if (_started) return;
    _started = true;
    final connectivity = Connectivity();
    _sub = (_changes ?? connectivity.onConnectivityChanged).listen(
      _onTransport,
      onError: (Object _) {},
    );
    unawaited(_readCurrent(_current ?? connectivity.checkConnectivity));
  }

  void stop() {
    _started = false;
    _sub?.cancel();
    _sub = null;
    _retry?.cancel();
    _retry = null;
  }

  /// A request just failed with a network error: check the server now rather
  /// than waiting for the OS to notice.
  Future<void> reportFailure() => _confirm();

  /// Confirms that the API is reachable, independent of OS network reporting.
  Future<bool> checkReachability() {
    final inFlight = _probeInFlight;
    if (inFlight != null) return inFlight;

    late final Future<bool> probe;
    probe = _runProbe().whenComplete(() {
      if (identical(_probeInFlight, probe)) _probeInFlight = null;
    });
    _probeInFlight = probe;
    return probe;
  }

  /// Tests: drives a transport change by hand.
  @visibleForTesting
  Future<void> onTransport(List<ConnectivityResult> results) =>
      _onTransport(results);

  Future<void> _readCurrent(
    Future<List<ConnectivityResult>> Function() read,
  ) async {
    try {
      await _onTransport(await read());
    } catch (_) {}
  }

  Future<void> _onTransport(List<ConnectivityResult> results) async {
    final none =
        results.isEmpty || results.every((r) => r == ConnectivityResult.none);
    if (none) {
      if (isWeb) {
        await _confirm();
      } else {
        _set(LinkState.offline);
      }
      return;
    }
    await _confirm();
  }

  /// Asks the server; sets the state from the answer.
  Future<void> _confirm() async {
    await checkReachability();
  }

  Future<bool> _runProbe() async {
    bool reachable;
    try {
      reachable = await _probe();
    } catch (_) {
      reachable = false;
    }
    _set(reachable ? LinkState.online : LinkState.offline);
    return reachable;
  }

  void _set(LinkState next) {
    _retry?.cancel();
    _retry = null;
    if (next == LinkState.offline) {
      _retry = _timer(retryEvery, () {
        _retry = null;
        unawaited(_confirm());
      });
    }
    if (next == _state) return;
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  static Future<bool> _defaultProbe() async {
    try {
      await http
          .get(Uri.parse(ApiConstants.clientFlagsEndpoint))
          .timeout(const Duration(seconds: 4));
      return true;
    } catch (_) {
      return false;
    }
  }
}
