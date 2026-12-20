import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';

/// How the ARSB's own sounds share the phone's speaker with the driver's
/// navigation app.
///
/// A safety prompt or alert tone must not shut the turn-by-turn voice up, so
/// playback **ducks** (Android: transient-may-duck focus) or **mixes** (iOS:
/// ducking there would force the play-and-record category, which can route the
/// sound to the earpiece instead of the car) rather than taking exclusive
/// audio focus. It still plays when the ringer switch is on silent — it is a
/// safety message.
AudioContext arsbAudioContext({required bool android}) => AudioContextConfig(
      focus: android ? AudioContextConfigFocus.duckOthers : AudioContextConfigFocus.mixWithOthers,
      respectSilence: false,
      stayAwake: false,
    ).build();

bool _configured = false;

/// Applies [arsbAudioContext] as the default for every audioplayers player
/// (the check-in prompt, the geofence tone, the app's chimes). Idempotent and
/// never throws.
Future<void> configureArsbAudio() async {
  if (_configured) return;
  _configured = true;
  try {
    await AudioPlayer.global.setAudioContext(arsbAudioContext(android: Platform.isAndroid));
  } catch (_) {
    _configured = false; // try again on the next use
  }
}
