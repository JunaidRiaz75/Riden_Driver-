import 'dart:async';
import 'dart:typed_data';

import 'package:riden_driver_app/services/arsb_voice_player.dart';
import 'package:riden_driver_app/services/arsb_voice_recorder.dart';

/// Records what would have been played or spoken.
class FakeAudioBackend implements ArsbAudioBackend {
  final List<({Uint8List bytes, String mime})> played = [];
  final List<({String text, String? language})> spoken = [];
  int stops = 0;

  /// Thrown by [playBytes] (e.g. a format this phone cannot decode).
  Object? playError;

  /// Thrown by [speak].
  Object? speakError;

  /// Thrown by [stop].
  Object? stopError;

  @override
  Future<void> playBytes(Uint8List bytes, String mime) async {
    if (playError != null) throw playError!;
    played.add((bytes: bytes, mime: mime));
  }

  @override
  void speak(String text, {String? language}) {
    if (speakError != null) throw speakError!;
    spoken.add((text: text, language: language));
  }

  @override
  Future<void> stop() async {
    stops++;
    if (stopError != null) throw stopError!;
  }
}

/// A microphone the test controls.
class FakeRecorder implements ArsbRecorder {
  /// Whether [ensureAccess] says yes.
  bool access = true;

  /// Make [start] throw, as a busy or broken mic would.
  bool startThrows = false;

  /// What [stop] returns (the captured WAV), or null for "nothing usable".
  Uint8List? captured = Uint8List.fromList(List<int>.filled(5000, 7));

  /// Holds [ensureAccess] / [start] until completed.
  Completer<void>? accessGate;
  Completer<void>? startGate;

  final List<String> log = [];

  int count(String what) => log.where((e) => e == what).length;

  @override
  Future<bool> ensureAccess() async {
    log.add('access');
    final g = accessGate;
    if (g != null) await g.future;
    return access;
  }

  @override
  Future<void> start() async {
    log.add('start');
    final g = startGate;
    if (g != null) await g.future;
    if (startThrows) throw StateError('mic busy');
  }

  @override
  Future<Uint8List?> stop() async {
    log.add('stop');
    return captured;
  }

  @override
  Future<void> cancel() async => log.add('cancel');

  @override
  Future<void> openSettings() async => log.add('settings');

  @override
  Future<void> dispose() async => log.add('dispose');
}
