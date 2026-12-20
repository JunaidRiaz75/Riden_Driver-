import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/arsb_voice_player.dart';

import 'support/fake_audio.dart';

String b64(List<int> bytes) => base64Encode(bytes);

void main() {
  group('ArsbVoicePlayer.say', () {
    test('plays the server audio when it can', () async {
      final backend = FakeAudioBackend();
      final mode = await ArsbVoicePlayer(backend).say(
        text: 'Please say maple',
        audioB64: b64([1, 2, 3, 4]),
        mime: 'audio/ogg',
      );
      expect(mode, ArsbSpeechMode.audio);
      expect(backend.played.single.bytes, Uint8List.fromList([1, 2, 3, 4]));
      expect(backend.played.single.mime, 'audio/ogg');
      expect(backend.spoken, isEmpty);
    });

    test('with no MIME given it assumes MP3', () async {
      final backend = FakeAudioBackend();
      await ArsbVoicePlayer(backend).say(text: 't', audioB64: b64([1]));
      expect(backend.played.single.mime, 'audio/mpeg');
    });

    test('passes the MIME type through (iOS needs it for an extension-less file)', () async {
      final backend = FakeAudioBackend();
      await ArsbVoicePlayer(backend).say(text: 't', audioB64: b64([1]), mime: 'audio/mpeg');
      expect(backend.played.single.mime, 'audio/mpeg');
    });

    test('speaks the text when the audio cannot be played', () async {
      final backend = FakeAudioBackend()..playError = StateError('cannot decode ogg');
      final mode = await ArsbVoicePlayer(backend)
          .say(text: 'Please say maple', audioB64: b64([1, 2, 3]), language: 'en-CA');
      expect(mode, ArsbSpeechMode.tts);
      expect(backend.spoken.single.text, 'Please say maple');
      expect(backend.spoken.single.language, 'en-CA');
    });

    test('speaks the text when there is no audio at all', () async {
      final backend = FakeAudioBackend();
      final mode = await ArsbVoicePlayer(backend).say(text: 'Just checking in', language: 'fr-CA');
      expect(mode, ArsbSpeechMode.tts);
      expect(backend.played, isEmpty, reason: 'no play attempt with nothing to play');
      expect(backend.spoken.single.language, 'fr-CA');
    });

    test('speaks the text when the audio is not valid base64', () async {
      final backend = FakeAudioBackend();
      final mode = await ArsbVoicePlayer(backend).say(text: 'Say maple', audioB64: '%%%not-base64%%%');
      expect(mode, ArsbSpeechMode.tts);
      expect(backend.played, isEmpty);
    });

    test('trims the text before speaking it', () async {
      final backend = FakeAudioBackend();
      await ArsbVoicePlayer(backend).say(text: '  Say maple  ');
      expect(backend.spoken.single.text, 'Say maple');
    });

    test('is silent only when there is truly nothing to say', () async {
      final backend = FakeAudioBackend();
      expect(await ArsbVoicePlayer(backend).say(text: ''), ArsbSpeechMode.silent);
      expect(await ArsbVoicePlayer(backend).say(text: '   ', audioB64: ''), ArsbSpeechMode.silent);
      expect(backend.played, isEmpty);
      expect(backend.spoken, isEmpty);
    });

    test('never throws, however badly the backends fail', () async {
      final backend = FakeAudioBackend()
        ..playError = StateError('no codec')
        ..speakError = StateError('no tts engine');
      final mode = await ArsbVoicePlayer(backend).say(text: 'Say maple', audioB64: b64([1, 2]));
      expect(mode, ArsbSpeechMode.silent);
    });

    test('stop swallows errors', () async {
      final backend = FakeAudioBackend()..stopError = StateError('player gone');
      await ArsbVoicePlayer(backend).stop();
      expect(backend.stops, 1);
    });
  });
}
