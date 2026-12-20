import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';

/// The small synchronous key-value store the ARSB UI layer keeps its markers
/// in: the AI-status cache, the document banner's last-checked time and the
/// dismissed-banner keys. Backed by GetStorage in the app; tests use
/// [MemoryArsbStore].
///
/// Storage is a convenience, never a dependency: when it can't be opened the
/// store falls back to memory for the session and nothing throws.
abstract class ArsbStore {
  /// Opens the backing file once; safe to call repeatedly.
  Future<void> ensureReady();

  T? read<T>(String key);

  Future<void> write(String key, Object? value);

  Future<void> remove(String key);

  Iterable<String> get keys;
}

/// Where the app-wide store lives. A test swaps in a [MemoryArsbStore].
class ArsbStores {
  const ArsbStores._();

  static ArsbStore instance = GetStorageArsbStore();

  /// Puts the real store back (a test's tearDown).
  @visibleForTesting
  static void resetForTests() => instance = GetStorageArsbStore();
}

class GetStorageArsbStore implements ArsbStore {
  GetStorageArsbStore({this.container = 'arsb_ui'});

  final String container;
  GetStorage? _box;
  final Map<String, Object?> _fallback = {};
  Future<void>? _opening;

  @override
  Future<void> ensureReady() => _opening ??= _open();

  Future<void> _open() async {
    try {
      if (await GetStorage.init(container)) _box = GetStorage(container);
    } catch (e) {
      debugPrint('[arsb-store] storage unavailable, using memory: $e');
    }
  }

  @override
  T? read<T>(String key) {
    final box = _box;
    final value = box != null ? box.read<Object?>(key) : _fallback[key];
    return value is T ? value : null;
  }

  @override
  Future<void> write(String key, Object? value) async {
    final box = _box;
    if (box == null) {
      _fallback[key] = value;
      return;
    }
    try {
      await box.write(key, value);
    } catch (_) {
      _fallback[key] = value;
    }
  }

  @override
  Future<void> remove(String key) async {
    _fallback.remove(key);
    try {
      await _box?.remove(key);
    } catch (_) {}
  }

  @override
  Iterable<String> get keys {
    final box = _box;
    return <String>{
      ..._fallback.keys,
      if (box != null) ...box.getKeys<Iterable<dynamic>>().map((k) => '$k'),
    };
  }
}

class MemoryArsbStore implements ArsbStore {
  final Map<String, Object?> data = {};

  @override
  Future<void> ensureReady() async {}

  @override
  T? read<T>(String key) {
    final value = data[key];
    return value is T ? value : null;
  }

  @override
  Future<void> write(String key, Object? value) async => data[key] = value;

  @override
  Future<void> remove(String key) async => data.remove(key);

  @override
  Iterable<String> get keys => data.keys;
}
