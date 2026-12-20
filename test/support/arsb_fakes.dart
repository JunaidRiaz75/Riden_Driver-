// Fakes for the ARSB telemetry service's test seams: a socket, the frame
// timer and the GPS stream, plus a Rig that installs them and counts what the
// service leaves alive.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riden_driver_app/services/arsb_telemetry_service.dart';

/// A WebSocket that records what the app sends and, like the real one, shows
/// its listeners `onDone` (asynchronously) once it is closed.
class FakeSocket extends Stream<dynamic> implements WebSocket {
  final _fromServer = StreamController<dynamic>();
  final List<String> sent = [];
  bool closed = false;

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      _fromServer.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  void add(dynamic data) => sent.add(data as String);

  @override
  Future<dynamic> close([int? code, String? reason]) async {
    closed = true;
    // Not awaited: a controller nobody listens to never completes close().
    if (!_fromServer.isClosed) unawaited(_fromServer.close());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeTimer implements Timer {
  FakeTimer(this.callback);
  final void Function(Timer) callback;
  bool cancelled = false;
  int _tick = 0;

  @override
  void cancel() => cancelled = true;

  @override
  bool get isActive => !cancelled;

  @override
  int get tick => _tick;

  void fire() {
    if (cancelled) return;
    _tick++;
    callback(this);
  }
}

Position pos({double speed = 10}) => Position(
      longitude: -97.1384,
      latitude: 49.8951,
      timestamp: DateTime.utc(2026, 10, 3, 15),
      accuracy: 8,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 90,
      headingAccuracy: 0,
      speed: speed,
      speedAccuracy: 0,
    );

/// Everything the service creates, so a test can count what is still alive.
class Rig {
  final List<String> urls = [];
  final List<FakeSocket> sockets = [];
  final List<FakeTimer> timers = [];
  final List<StreamController<Position>> gps = [];

  /// Set to make connect attempts wait (then complete them by hand).
  Completer<void>? connectGate;

  /// Fail this many connect attempts before accepting one.
  int failConnects = 0;

  void install() {
    ArsbTelemetryService.tokenProvider = () async => 'a.b.c';
    ArsbTelemetryService.connector = (url, {headers}) async {
      urls.add(url);
      final gate = connectGate;
      if (gate != null) await gate.future;
      if (failConnects > 0) {
        failConnects--;
        throw const SocketException('refused');
      }
      final socket = FakeSocket();
      sockets.add(socket);
      return socket;
    };
    ArsbTelemetryService.positionStreamFactory = () {
      final c = StreamController<Position>();
      gps.add(c);
      return c.stream;
    };
    ArsbTelemetryService.frameTimerFactory = (period, callback) {
      final t = FakeTimer(callback);
      timers.add(t);
      return t;
    };
    ArsbTelemetryService.reconnectDelay = const Duration(milliseconds: 20);
  }

  int get liveTimers => timers.where((t) => t.isActive).length;
  int get openSockets => sockets.where((s) => !s.closed).length;
  int get liveGpsListeners => gps.where((c) => c.hasListener).length;

  /// Lets queued socket/stream events and any 20 ms reconnect timer run.
  Future<void> settle() async {
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await pumpEventQueue();
  }
}

/// Undo [Rig.install] (call from tearDown, after stopping the service).
void uninstallArsbSeams() {
  ArsbTelemetryService.tokenProvider = null;
  ArsbTelemetryService.connector = null;
  ArsbTelemetryService.positionStreamFactory = null;
  ArsbTelemetryService.frameTimerFactory = null;
  ArsbTelemetryService.reconnectDelay = const Duration(seconds: 5);
}
