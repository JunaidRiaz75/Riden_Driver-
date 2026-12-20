import 'dart:async';

/// A hand-fired periodic timer: tests call [fire] instead of waiting.
class FakePeriodicTimer implements Timer {
  FakePeriodicTimer(this.period, this.callback);

  final Duration period;
  final void Function(Timer) callback;
  bool cancelled = false;
  int _ticks = 0;

  void fire() {
    if (cancelled) return;
    _ticks++;
    callback(this);
  }

  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled;
  @override
  int get tick => _ticks;
}

/// Records the periodic timers a controller creates.
class FakePeriodicFactory {
  final List<FakePeriodicTimer> created = [];

  Timer call(Duration period, void Function(Timer) callback) {
    final t = FakePeriodicTimer(period, callback);
    created.add(t);
    return t;
  }

  FakePeriodicTimer get last => created.last;
}
