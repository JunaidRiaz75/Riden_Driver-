import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:riden_driver_app/theme/app_typography.dart';

class RidenSnackbar {
  static const notificationSoundAsset = 'sounds/notification.mpeg';
  static const messageSoundAsset = 'sounds/message.wav';
  static const callSoundAsset = 'sounds/call_ring.wav';

  // One soft, distinct sound per alert (synthesised for Riden, no third-party
  // samples) so a driver can tell them apart without looking. The trip
  // request keeps its own ringtone (sounds/ride_request.mp3).
  static const successSoundAsset = 'sounds/success.wav';
  static const errorSoundAsset = 'sounds/error.wav';
  static const warningSoundAsset = 'sounds/warning.wav';
  static const goOnlineSoundAsset = 'sounds/go_online.wav';
  static const goOfflineSoundAsset = 'sounds/go_offline.wav';
  static const rideCancelledSoundAsset = 'sounds/ride_cancelled.wav';
  static const attentionSoundAsset = 'sounds/attention.wav';
  static const statusUpdateSoundAsset = 'sounds/status_update.wav';
  static const tipSoundAsset = 'sounds/tip_received.wav';
  static const safetyCheckinSoundAsset = 'sounds/safety_checkin.wav';
  static const zoneSoundAsset = 'sounds/zone_ping.wav';

  /// Tests: sees every success / error / warning toast (kind, title, message)
  /// before it is shown. May throw, to simulate a failing toast.
  @visibleForTesting
  static void Function(String kind, String title, String message)? debugSink;

  /// Tests: every sound played, as its asset path (e.g. [goOnlineSoundAsset]),
  /// in call order. Covers every sound routed through [_play] (go-online,
  /// go-offline, success, error, notification, safety check-in, zone) plus
  /// [playWarningSound]. Other sounds (their own dedicated player — tips,
  /// ride request, messages, calls, attention, status change) aren't
  /// recorded here; add them the same way if a test ever needs them. There's
  /// no visual toast to catch a bare sound call on via [debugSink], so Go
  /// Online/Offline sound-timing tests read this instead of mocking
  /// AudioPlayer. Tests must clear it themselves between cases.
  @visibleForTesting
  static final List<String> playedSounds = [];

  static final AudioPlayer _audioPlayer = AudioPlayer();

  // Dedicated player for warning() only — kept separate from _audioPlayer
  // (shared by success/error/notification/ride-offer sounds) so a socket
  // event's playSound() firing close in time to a warning() can never race
  // it on the same native player and change which asset is actually heard.
  static final AudioPlayer _warningPlayer = AudioPlayer();
  static final AudioPlayer _messagePlayer = AudioPlayer();

  // Dedicated player for the ride-request "ringtone" only, given its own
  // AudioContext (set before every play, see playRideRequestSound()) so it
  // respects the phone's silent/mute switch — unlike every other sound in
  // this file (success/error/warning/notification/go-online/go-offline/
  // message/ride-cancelled), which intentionally keep playing through
  // silent mode since those aren't safety-critical. Scoped ONLY to
  // playRideRequestSound() per explicit product decision.
  static final AudioPlayer _rideRequestPlayer = AudioPlayer();
  static final AudioPlayer _callPlayer = AudioPlayer();
  static final Set<String> _playedMessageKeys = <String>{};
  static final Queue<String> _playedMessageKeyOrder = Queue<String>();
  static Future<void> _messageSoundQueue = Future<void>.value();
  static bool _callSoundActive = false;
  static final AudioContext _silenceRespectingContext = AudioContextConfig(
    respectSilence: true,
  ).build();

  // Dedicated players for the two push-notification categories below, same
  // reasoning as _warningPlayer: each on its own native player so it can
  // never race another sound and change what's actually heard.
  static final AudioPlayer _attentionPlayer = AudioPlayer();
  static final AudioPlayer _statusChangePlayer = AudioPlayer();

  static Future<void> _play(String asset, void Function() haptic) async {
    playedSounds.add(asset);
    try {
      haptic();
      await _audioPlayer.play(AssetSource(asset));
    } catch (e) {
      debugPrint('Error in feedback: $e');
    }
  }

  static Future<void> playSound() =>
      _play(notificationSoundAsset, HapticFeedback.mediumImpact);

  static Future<void> playSuccessSound() =>
      _play(successSoundAsset, HapticFeedback.mediumImpact);

  static Future<void> playErrorSound() =>
      _play(errorSoundAsset, HapticFeedback.mediumImpact);

  /// Riden checking on the driver mid-trip (ride check prompt).
  static Future<void> playSafetyCheckinSound() =>
      _play(safetyCheckinSoundAsset, HapticFeedback.mediumImpact);

  /// Entering / leaving a zone (geofence banner).
  static Future<void> playZoneSound() =>
      _play(zoneSoundAsset, HapticFeedback.lightImpact);

  /// A rider tipped the driver.
  static Future<void> playTipSound() async {
    try {
      HapticFeedback.mediumImpact();
      await _statusChangePlayer.play(AssetSource(tipSoundAsset));
    } catch (e) {
      debugPrint('Error in feedback: $e');
    }
  }

  /// Distinct sound for a new ride request card appearing — kept separate
  /// from the general notification sound so the driver can tell "a ride
  /// just came in" apart from chat/alert notifications by ear alone. Unlike
  /// every other sound here, this one respects the phone's silent/mute
  /// switch (explicit product decision), via its own dedicated player.
  static Future<void> playRideRequestSound() async {
    try {
      HapticFeedback.mediumImpact();
      await _rideRequestPlayer.setAudioContext(_silenceRespectingContext);
      await _rideRequestPlayer.play(AssetSource('sounds/ride_request.mp3'));
    } catch (e) {
      debugPrint('Error in feedback: $e');
    }
  }

  /// Cuts the ride-request sound off immediately — called the moment the
  /// driver accepts, declines, or the request is otherwise dismissed, so a
  /// still-playing ringtone doesn't linger past that action.
  static Future<void> stopRideRequestSound() async {
    try {
      await _rideRequestPlayer.stop();
    } catch (_) {}
  }

  /// Chat message arriving (driver<->passenger) — distinct from the general
  /// notification sound so a new message is recognizable by ear.
  static void playMessageSound({String? dedupeKey}) {
    if (dedupeKey != null && dedupeKey.isNotEmpty) {
      if (!_playedMessageKeys.add(dedupeKey)) return;
      _playedMessageKeyOrder.addLast(dedupeKey);
      if (_playedMessageKeyOrder.length > 256) {
        _playedMessageKeys.remove(_playedMessageKeyOrder.removeFirst());
      }
    }
    HapticFeedback.mediumImpact();
    _messageSoundQueue = _messageSoundQueue.then((_) async {
      try {
        final completed = _messagePlayer.onPlayerComplete.first;
        await _messagePlayer.play(AssetSource(messageSoundAsset));
        await completed.timeout(const Duration(milliseconds: 4500));
      } catch (e) {
        debugPrint('Error playing message sound: $e');
      }
    });
  }

  /// Starts the incoming-call ringtone. Repeated call events reuse the active
  /// loop rather than restarting or overlapping it.
  static Future<void> startCallSound() async {
    if (_callSoundActive) return;
    _callSoundActive = true;
    try {
      await _callPlayer.setReleaseMode(ReleaseMode.loop);
      if (!_callSoundActive) return;
      await _callPlayer.play(AssetSource(callSoundAsset));
    } catch (e) {
      _callSoundActive = false;
      debugPrint('Error playing incoming-call sound: $e');
    }
  }

  /// Stops the ringtone when the incoming-call screen is dismissed.
  static Future<void> stopCallSound() async {
    _callSoundActive = false;
    try {
      await _callPlayer.stop();
    } catch (e) {
      debugPrint('Error stopping incoming-call sound: $e');
    }
  }

  // mediumImpact — a clearly felt but short buzz, not the heaviest level;
  // scoped to these status/notification events only, not general taps.
  static void playGoOnlineSound() {
    _play(goOnlineSoundAsset, HapticFeedback.mediumImpact);
  }

  static void playGoOfflineSound() {
    _play(goOfflineSoundAsset, HapticFeedback.mediumImpact);
  }

  /// Single source of truth for warning()'s sound — always this one asset,
  /// one play() call, on its own dedicated player (see _warningPlayer
  /// above), so every warning (1st, 2nd, 3rd, ...) plays exactly once and
  /// sounds identical no matter what else is playing.
  static Future<void> playWarningSound() async {
    playedSounds.add(warningSoundAsset);
    try {
      HapticFeedback.mediumImpact();
      await _warningPlayer.play(AssetSource(warningSoundAsset));
    } catch (e) {
      debugPrint('Error in feedback: $e');
    }
  }

  /// Alert for the passenger cancelling an in-progress ride — a heavier
  /// haptic than the general notification sound since this needs to
  /// interrupt whatever the driver is doing right now.
  static void playRideCancelledSound() =>
      _play(rideCancelledSoundAsset, HapticFeedback.heavyImpact);

  /// A push that needs the driver's action: docqc_retake, document_request,
  /// a document expiring, a lost-item report/message. Distinct from
  /// playWarningSound() (in-app validation/refusal warnings elsewhere in the
  /// app) — scoped to these push-notification events only.
  static Future<void> playAttentionSound() async {
    try {
      HapticFeedback.mediumImpact();
      await _attentionPlayer.play(AssetSource(attentionSoundAsset));
    } catch (e) {
      debugPrint('Error in feedback: $e');
    }
  }

  /// A push reporting something changed, no action needed: a tip received,
  /// a driver-activation decision, an earnings adjustment, a trip-issue
  /// review, or any other push without a more specific sound. Distinct from
  /// playSound() (used across the whole app for general success/error
  /// feedback) — scoped to these push-notification events only.
  static Future<void> playStatusChangeSound() async {
    try {
      HapticFeedback.mediumImpact();
      await _statusChangePlayer
          .play(AssetSource(statusUpdateSoundAsset));
    } catch (e) {
      debugPrint('Error in feedback: $e');
    }
  }

  static void success({
    required String title,
    required String message,
    bool playFeedback = true,
  }) {
    debugSink?.call('success', title, message);
    if (playFeedback) playSuccessSound();
    Get.snackbar(
      '',
      '',
      titleText: Text(title, style: AppTypography.h3(const Color(0xFF1E4D37))),
      messageText: Text(
        message,
        style: AppTypography.bodyMedium(const Color(0xFF1E4D37)),
      ),
      icon: Container(
        margin: EdgeInsets.only(left: 10.w),
        padding: EdgeInsets.all(8.r),
        decoration: const BoxDecoration(
          color: Color(0xFF1E4D37),
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.check_circle_outline,
          color: const Color(0xFF8FCBB0),
          size: 24.sp,
        ),
      ),
      backgroundColor: const Color(0xFF8FCBB0).withValues(alpha: 0.95),
      snackPosition: SnackPosition.TOP,
      margin: EdgeInsets.symmetric(horizontal: 20.w, vertical: 20.h),
      borderRadius: 15.r,
      duration: const Duration(seconds: 4),
      isDismissible: true,
      forwardAnimationCurve: Curves.easeOutBack,
      boxShadows: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.2),
          blurRadius: 15,
          offset: const Offset(0, 8),
        ),
      ],
      shouldIconPulse: true,
      barBlur: 20,
    );
  }

  static void warning({
    required String title,
    required String message,
    bool playFeedback = true,
  }) {
    debugSink?.call('warning', title, message);
    if (playFeedback) playWarningSound();
    Get.snackbar(
      '',
      '',
      titleText: Text(title, style: AppTypography.h3(const Color(0xFF453505))),
      messageText: Text(
        message,
        style: AppTypography.bodyMedium(const Color(0xFF453505)),
      ),
      icon: Container(
        margin: EdgeInsets.only(left: 10.w),
        padding: EdgeInsets.all(8.r),
        decoration: const BoxDecoration(
          color: Color(0xFF453505),
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.warning_amber_rounded,
          color: const Color(0xFFFFB800),
          size: 24.sp,
        ),
      ),
      backgroundColor: const Color(0xFFFFB800).withValues(alpha: 0.95),
      snackPosition: SnackPosition.TOP,
      margin: EdgeInsets.symmetric(horizontal: 20.w, vertical: 20.h),
      borderRadius: 15.r,
      duration: const Duration(seconds: 4),
      isDismissible: true,
      forwardAnimationCurve: Curves.easeOutBack,
      boxShadows: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.2),
          blurRadius: 15,
          offset: const Offset(0, 8),
        ),
      ],
      shouldIconPulse: true,
      barBlur: 20,
    );
  }

  static void error({
    required String title,
    required String message,
    bool playFeedback = true,
  }) {
    debugSink?.call('error', title, message);
    if (playFeedback) playErrorSound();
    Get.snackbar(
      '',
      '',
      titleText: Text(title, style: AppTypography.h3(const Color(0xFF4D1E1E))),
      messageText: Text(
        message,
        style: AppTypography.bodyMedium(const Color(0xFF4D1E1E)),
      ),
      icon: Container(
        margin: EdgeInsets.only(left: 10.w),
        padding: EdgeInsets.all(8.r),
        decoration: const BoxDecoration(
          color: Color(0xFF4D1E1E),
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.error_outline_rounded,
          color: const Color(0xFFEC8686),
          size: 24.sp,
        ),
      ),
      backgroundColor: const Color(0xFFEC8686).withValues(alpha: 0.95),
      snackPosition: SnackPosition.TOP,
      margin: EdgeInsets.symmetric(horizontal: 20.w, vertical: 20.h),
      borderRadius: 15.r,
      duration: const Duration(seconds: 4),
      isDismissible: true,
      forwardAnimationCurve: Curves.easeOutBack,
      boxShadows: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.2),
          blurRadius: 15,
          offset: const Offset(0, 8),
        ),
      ],
      shouldIconPulse: true,
      barBlur: 20,
    );
  }
}
