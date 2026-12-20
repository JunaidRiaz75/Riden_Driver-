import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:riden_driver_app/models/arsb_message.dart';
import 'package:riden_driver_app/services/tts_service.dart';
import 'package:riden_driver_app/utils/arsb_audio_session.dart';

/// How a prompt ended up being delivered.
enum ArsbSpeechMode {
  /// The server's synthesised audio played.
  audio,

  /// The phone's own text-to-speech read the text.
  tts,

  /// Nothing could be played or spoken.
  silent,
}

/// The two ways a prompt can reach the driver's ears, so the choice between
/// them can be tested without a device.
abstract class ArsbAudioBackend {
  /// Starts playing [bytes] and completes once playback has begun. Throws when
  /// this platform cannot play that format.
  Future<void> playBytes(Uint8List bytes, String mime);

  /// Reads [text] aloud (fire-and-forget: does not wait for it to finish).
  void speak(String text, {String? language});

  Future<void> stop();
}

/// Plays the audio the server sends with a check-in or nudge — and speaks the
/// text instead when that audio is empty, undecodable, or in a format this
/// phone cannot play. A safety prompt must never be silent just because of a
/// codec.
///
/// Known platform limit: the contract's OGG/Opus plays on Android but iOS's
/// AVPlayer is not guaranteed to decode Ogg, so on iOS this may land on the
/// text-to-speech path. A server that sends MP3/AAC (and says so in
/// `audio_mime`) plays natively on both.
class ArsbVoicePlayer {
  ArsbVoicePlayer(this._backend);

  static final ArsbVoicePlayer I = ArsbVoicePlayer(_DeviceAudioBackend());

  final ArsbAudioBackend _backend;

  Future<ArsbSpeechMode> say({
    required String text,
    String audioB64 = '',
    String mime = kArsbDefaultAudioMime,
    String? language,
  }) async {
    final bytes = decodeArsbAudio(audioB64);
    if (bytes != null) {
      try {
        await _backend.playBytes(bytes, mime);
        return ArsbSpeechMode.audio;
      } catch (_) {
        // Fall through to the phone's own voice.
      }
    }
    final clean = text.trim();
    if (clean.isNotEmpty) {
      try {
        _backend.speak(clean, language: language);
        return ArsbSpeechMode.tts;
      } catch (_) {}
    }
    return ArsbSpeechMode.silent;
  }

  Future<void> stop() async {
    try {
      await _backend.stop();
    } catch (_) {}
  }
}

class _DeviceAudioBackend implements ArsbAudioBackend {
  /// Created on first use so merely importing this file touches no plugin.
  late final AudioPlayer _player = AudioPlayer();

  /// How long to wait for the player to report the audio as playable before
  /// giving up on it (audioplayers' own preparation timeout is 30 s — longer
  /// than the driver has to answer).
  static const Duration _prepareTimeout = Duration(seconds: 4);

  @override
  Future<void> playBytes(Uint8List bytes, String mime) async {
    try {
      await configureArsbAudio(); // duck / mix: never silence the navigation voice
      await _player.stop();
      // `mimeType` matters: on iOS the bytes are written to an extension-less
      // temp file, so the type is the only hint AVPlayer gets.
      await _player
          .play(BytesSource(bytes, mimeType: mime))
          .timeout(_prepareTimeout);
    } catch (e) {
      try {
        await _player.stop();
      } catch (_) {}
      rethrow;
    }
  }

  @override
  void speak(String text, {String? language}) {
    unawaited(TtsService().speakPrompt(text, language: language));
  }

  @override
  Future<void> stop() async {
    // Dispatch BOTH stops now. Awaiting the audio player first let the text-to-
    // speech stop land after a replacement prompt had already started, cutting
    // it off.
    final tts = TtsService().stop();
    try {
      await _player.stop();
    } catch (_) {}
    await tts;
  }
}
