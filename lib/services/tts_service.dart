import 'dart:async' show Completer;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_tts/flutter_tts.dart';

/// Speaks incoming passenger chat messages aloud so the driver doesn't have
/// to glance at (or unlock) the phone while actively navigating a ride.
/// A thin singleton wrapper, matching the app's other service classes
/// (ChatService, CallService, MapCacheService).
class TtsService {
  static final TtsService _instance = TtsService._internal();
  factory TtsService() => _instance;
  TtsService._internal();

  /// Tests: a fresh instance (the real one configures itself once and keeps it).
  @visibleForTesting
  TtsService.forTest();

  final FlutterTts _tts = FlutterTts();
  bool _configured = false;

  Future<void> _configure() async {
    if (_configured) return;
    _configured = true;
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      // Voice messages shouldn't get cut off by the next one arriving —
      // queue them instead of interrupting mid-sentence.
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {}
  }

  /// Reads a passenger message aloud, prefixed for context since the driver
  /// is listening rather than reading.
  ///
  /// A navigation prompt being spoken is never cut off: the message waits
  /// for it (and any prompts queued behind it) to finish. Otherwise it cuts
  /// off what is playing (an older chat message).
  Future<void> speakMessage(String senderName, String text) async {
    if (text.trim().isEmpty) return;
    await _configure();
    try {
      if (_navPending > 0) {
        // Bounded: a nav prompt's own speak() is already capped (see
        // [speak]), but this waits defensively too — a message must never
        // stay silent forever just because the nav-pending bookkeeping
        // didn't clear.
        try {
          await _waitForNavIdle().timeout(const Duration(seconds: 12));
        } catch (_) {}
      } else {
        await _tts.stop();
      }
      final label = senderName.trim().isEmpty ? 'Passenger' : senderName.trim();
      await _tts.speak('Message from $label: $text').timeout(const Duration(seconds: 12));
    } catch (_) {}
  }

  Future<void> _waitForNavIdle() async {
    while (_navPending > 0) {
      await _navIdle?.future;
    }
  }

  /// Navigation prompts in flight (speak() awaits completion), and a signal
  /// completed when the last one finishes.
  int _navPending = 0;
  Completer<void>? _navIdle;

  /// Speaks a navigation prompt. Prompts queue behind each other (and a chat
  /// message) instead of cutting them off.
  ///
  /// Bounded with a timeout: `awaitSpeakCompletion(true)` means this future
  /// only resolves when the native completion callback fires, and on iOS
  /// that callback can occasionally never arrive (seen on the very first
  /// utterance right after launch). Without a timeout here, [_navPending]
  /// would stay stuck above zero forever, and [speakMessage] waits on it
  /// before speaking a word — one hung nav prompt silently muted every chat
  /// message announcement for the rest of the session.
  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    await _configure();
    if (_navPending++ == 0) _navIdle = Completer<void>();
    try {
      await _tts.speak(text).timeout(const Duration(seconds: 12));
    } catch (_) {
    } finally {
      if (--_navPending == 0) _navIdle?.complete();
    }
  }

  /// Speaks [text] exactly as given, cutting off whatever is playing — for prompts
  /// that are not a passenger message or a navigation cue (the ARSB safety
  /// check-in). [language] is a BCP-47 tag such as `en-CA` / `fr-CA`; the chat
  /// read-out voice is restored afterwards.
  ///
  /// Unlike [speak] (navigation prompts queue behind each other and are never
  /// cut off), this interrupts, and it is the only path that shares the speaker
  /// with the driver's navigation app (see [_configureForPrompts]).
  Future<void> speakPrompt(String text, {String? language}) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    await _configure();
    await _configureForPrompts();
    try {
      await _tts.stop();
      if (language != null) await _tts.setLanguage(language);
      await _tts.speak(clean);
    } catch (_) {
    } finally {
      if (language != null) {
        try {
          await _tts.setLanguage('en-US');
        } catch (_) {}
      }
    }
  }

  bool _promptAudioConfigured = false;

  /// Voice check-in prompts share the speaker with the driver's navigation app
  /// instead of taking it over: iOS ducks other audio while we speak (and
  /// restores it after); Android tags the speech as navigation guidance so the
  /// system ducks and routes it the way it does for a maps app.
  ///
  /// Applied the first time a prompt is spoken and not before, so nothing about
  /// chat read-outs or navigation prompts changes for a driver who never gets a
  /// voice check-in (the feature is off by default).
  Future<void> _configureForPrompts() async {
    if (_promptAudioConfigured) return;
    _promptAudioConfigured = true;
    try {
      if (isIOS()) {
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          [IosTextToSpeechAudioCategoryOptions.duckOthers],
          IosTextToSpeechAudioMode.voicePrompt,
        );
      } else if (isAndroid()) {
        await _tts.setAudioAttributesForNavigation();
      }
    } catch (_) {}
  }

  /// Tests: pretend to be another platform.
  @visibleForTesting
  static bool Function() isIOS = () => Platform.isIOS;
  @visibleForTesting
  static bool Function() isAndroid = () => Platform.isAndroid;

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
