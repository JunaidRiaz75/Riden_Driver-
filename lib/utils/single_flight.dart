/// Shares one in-flight task between concurrent callers: while a run is
/// pending every caller gets the same Future; once it completes (value or
/// error) the next call starts a fresh run. Pure Dart so it can be unit tested.
class SingleFlight<T> {
  Future<T>? _inFlight;

  Future<T> run(Future<T> Function() task) {
    final existing = _inFlight;
    if (existing != null) return existing;
    // The flag is cleared inside the future handed to callers, so it is
    // already reset by the time any caller resumes and can start a new run.
    final future = Future<T>.sync(task).whenComplete(() {
      _inFlight = null;
    });
    _inFlight = future;
    return future;
  }
}
