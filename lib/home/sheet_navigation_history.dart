class SheetNavigationHistory<T> {
  final List<T> _states = [];

  bool get isNotEmpty => _states.isNotEmpty;

  void record(T previous) => _states.add(previous);

  T? popPrevious() => _states.isEmpty ? null : _states.removeLast();

  T? homeState(bool Function(T state) isHomeState) {
    for (final state in _states) {
      if (isHomeState(state)) return state;
    }
    return null;
  }

  void clear() => _states.clear();

  /// Rewrites every recorded state, e.g. when the driver's online flag
  /// changed underneath open sheets and an "online" entry would now land
  /// an offline driver on the Online screen.
  void updateAll(T Function(T state) update) {
    for (var i = 0; i < _states.length; i++) {
      _states[i] = update(_states[i]);
    }
  }
}
