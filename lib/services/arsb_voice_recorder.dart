import 'dart:io';
import 'dart:typed_data';

import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

/// Captures the driver's spoken reply to a safety check-in.
///
/// An interface so the check-in flow can be tested without a microphone.
abstract class ArsbRecorder {
  /// True when the microphone may be used. The first call prompts the driver;
  /// a refusal is remembered by the OS and returns false without prompting.
  Future<bool> ensureAccess();

  /// Starts capturing 16 kHz mono PCM WAV. Throws if the mic cannot be opened.
  Future<void> start();

  /// Stops and returns the WAV bytes, or null when nothing usable was captured.
  /// The temporary file is deleted either way — the reply is never left on disk.
  Future<Uint8List?> stop();

  /// Stops and throws the recording away.
  Future<void> cancel();

  /// Sends the driver to the OS settings page where the mic can be re-enabled.
  Future<void> openSettings();

  Future<void> dispose();
}

/// The reply recording: 16 kHz mono PCM WAV, set up so it does not disturb the
/// driver's navigation audio.
///  * `audioInterruption: none` — do not pause/stop when another app talks;
///  * iOS: **duck** other audio while the mic is open (nav voice stays audible
///    but quieter and is restored afterwards) and allow only A2DP — not the
///    Bluetooth hands-free profile, which would flip the car's audio into its
///    low-quality call mode for the whole recording;
///  * Android: do not start a Bluetooth SCO connection for the same reason.
const RecordConfig arsbRecordConfig = RecordConfig(
  encoder: AudioEncoder.wav,
  sampleRate: 16000,
  numChannels: 1,
  audioInterruption: AudioInterruptionMode.none,
  iosConfig: IosRecordConfig(
    categoryOptions: [
      IosAudioCategoryOption.duckOthers,
      IosAudioCategoryOption.defaultToSpeaker,
      IosAudioCategoryOption.allowBluetoothA2DP,
    ],
  ),
  androidConfig: AndroidRecordConfig(manageBluetooth: false),
);

/// A WAV smaller than this holds no audio worth sending: the 44-byte header
/// plus a few milliseconds.
const int kArsbMinReplyBytes = 2000;

/// The real recorder: the `record` plugin writing a WAV to a private temp
/// file, which is read back and deleted as soon as the clip ends.
class DeviceArsbRecorder implements ArsbRecorder {
  /// Created on first use, so a check-in the driver never answers (and merely
  /// importing this file) touches no plugin.
  AudioRecorder? _plugin;
  AudioRecorder get _recorder => _plugin ??= AudioRecorder();
  Directory? _dir;
  String? _path;

  @override
  Future<bool> ensureAccess() async {
    try {
      // Prompts when undetermined; both platforms handle it natively.
      if (await _recorder.hasPermission()) return true;
    } catch (_) {}
    return false;
  }

  @override
  Future<void> start() async {
    await _cleanup();
    final dir = await Directory.systemTemp.createTemp('arsb_checkin_');
    _dir = dir;
    _path = '${dir.path}/reply.wav';
    await _recorder.start(arsbRecordConfig, path: _path!);
  }

  @override
  Future<Uint8List?> stop() async {
    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {}
    path ??= _path;
    Uint8List? bytes;
    try {
      if (path != null) {
        final file = File(path);
        if (await file.exists()) bytes = await file.readAsBytes();
      }
    } catch (_) {}
    await _cleanup();
    if (bytes == null || bytes.length < kArsbMinReplyBytes) return null;
    return bytes;
  }

  @override
  Future<void> cancel() async {
    try {
      await _plugin?.cancel();
    } catch (_) {}
    await _cleanup();
  }

  @override
  Future<void> openSettings() async {
    try {
      await openAppSettings();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    await cancel();
    try {
      await _plugin?.dispose();
    } catch (_) {}
    _plugin = null;
  }

  Future<void> _cleanup() async {
    final dir = _dir;
    _dir = null;
    _path = null;
    if (dir == null) return;
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}
