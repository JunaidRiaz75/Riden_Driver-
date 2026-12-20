import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';
import 'package:riden_driver_app/services/arsb_voice_recorder.dart';
import 'package:riden_driver_app/utils/arsb_audio_session.dart';

void main() {
  group('reply recording config', () {
    test('is 16 kHz mono WAV (the contract)', () {
      expect(arsbRecordConfig.encoder, AudioEncoder.wav);
      expect(arsbRecordConfig.sampleRate, 16000);
      expect(arsbRecordConfig.numChannels, 1);
    });

    test('does not pause or stop for other audio (navigation voice)', () {
      expect(arsbRecordConfig.audioInterruption, AudioInterruptionMode.none);
    });

    test('iOS ducks other audio instead of taking the session, and avoids the Bluetooth hands-free profile', () {
      final options = arsbRecordConfig.iosConfig.categoryOptions;
      expect(options, contains(IosAudioCategoryOption.duckOthers));
      expect(options, isNot(contains(IosAudioCategoryOption.allowBluetooth)),
          reason: 'HFP would flip the car audio into call mode');
    });

    test('Android does not start a Bluetooth SCO connection', () {
      expect(arsbRecordConfig.androidConfig.manageBluetooth, isFalse);
    });
  });

  group('playback context shared with navigation', () {
    test('Android asks for transient-may-duck focus (never exclusive focus)', () {
      final ctx = arsbAudioContext(android: true);
      expect(ctx.android.audioFocus, AndroidAudioFocus.gainTransientMayDuck);
    });

    test('iOS mixes with other audio and does not force play-and-record', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final ios = arsbAudioContext(android: false).iOS;
      expect(ios.options, contains(AVAudioSessionOptions.mixWithOthers));
      expect(ios.options, isNot(contains(AVAudioSessionOptions.duckOthers)));
      expect(ios.category, AVAudioSessionCategory.playback);
    });

    test('plays even with the ringer on silent (it is a safety message)', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      for (final android in [true, false]) {
        final ctx = arsbAudioContext(android: android);
        expect(ctx.android.usageType, isNot(AndroidUsageType.notificationRingtone));
        expect(ctx.iOS.category, isNot(AVAudioSessionCategory.ambient));
      }
    });
  });
}
