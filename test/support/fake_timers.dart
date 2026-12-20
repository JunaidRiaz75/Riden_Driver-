import 'dart:async';

/// A manually-fired timer: nothing happens until a test calls [fire].
class FakeTimer implements Timer {
  FakeTimer(this.delay, this._callback, this._onFire);

  final Duration delay;
  final void Function() _callback;
  final void Function(FakeTimer timer)? _onFire;
  bool cancelled = false;
  bool fired = false;

  @override
  bool get isActive => !cancelled && !fired;

  @override
  int get tick => fired ? 1 : 0;

  @override
  void cancel() => cancelled = true;

  void fire() {
    if (!isActive) return;
    fired = true;
    _onFire?.call(this);
    _callback();
  }
}

/// A clock tests move by hand (and that [FakeTimers] advance when they fire).
class FakeClock {
  FakeClock([DateTime? start]) : _now = start ?? DateTime.utc(2026, 10, 1, 12);

  DateTime _now;

  DateTime call() => _now;
  DateTime get now => _now;

  void advance(Duration d) => _now = _now.add(d);
}

/// Timers that only run when a test fires them. Pass [create] wherever a
/// `TimerFactory` is expected.
class FakeTimers {
  FakeTimers({this.clock});

  /// Advanced by each timer's delay when it fires, so code that reads the
  /// clock sees time pass.
  final FakeClock? clock;

  final List<FakeTimer> all = [];

  Timer create(Duration delay, void Function() callback) {
    final timer = FakeTimer(delay, callback, (t) => clock?.advance(t.delay));
    all.add(timer);
    return timer;
  }

  List<FakeTimer> get active => all.where((t) => t.isActive).toList();

  /// Delays of every timer ever created, in order.
  List<Duration> get delays => all.map((t) => t.delay).toList();

  /// Fires the oldest active timer; false if there is none.
  bool fireFirst() {
    final pending = active;
    if (pending.isEmpty) return false;
    pending.first.fire();
    return true;
  }

  /// Fires the newest active timer; false if there is none.
  bool fireLast() {
    final pending = active;
    if (pending.isEmpty) return false;
    pending.last.fire();
    return true;
  }

  /// Fires the first active timer whose delay is exactly [delay].
  bool fireDelay(Duration delay) {
    for (final t in active) {
      if (t.delay == delay) {
        t.fire();
        return true;
      }
    }
    return false;
  }
}
