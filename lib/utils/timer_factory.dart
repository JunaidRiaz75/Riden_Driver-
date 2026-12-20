import 'dart:async';

/// Creates a one-shot timer. Services that wait (reconnect backoff, report
/// polling) take one of these so tests can fire time by hand instead of
/// sleeping; production passes `Timer.new`.
typedef TimerFactory = Timer Function(Duration delay, void Function() callback);
