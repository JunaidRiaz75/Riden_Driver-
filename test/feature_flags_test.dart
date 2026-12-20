import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/Config/feature_flags.dart';

/// Every driver feature that ships dark must be OFF in a plain build, and the
/// switches must be flippable (and restorable) by a test.
void main() {
  tearDown(FeatureFlags.resetForTests);

  test('every flag is off by default', () {
    expect(FeatureFlags.arsbVoiceCheckin, isFalse);
    expect(FeatureFlags.driveReport, isFalse);
    expect(FeatureFlags.tipCelebration, isFalse);
    // Phase 1 trip-lifecycle UI.
    expect(FeatureFlags.arsbCardQueue, isFalse);
    expect(FeatureFlags.offlineActionQueue, isFalse);
    expect(FeatureFlags.autoArrive, isFalse);
    expect(FeatureFlags.atDestinationPrompt, isFalse);
    expect(FeatureFlags.tripCompleteCountUp, isFalse);
    expect(FeatureFlags.todayTicker, isFalse);
  });

  test('a test can flip each flag and resetForTests puts it back', () {
    FeatureFlags.arsbVoiceCheckin = true;
    FeatureFlags.driveReport = true;
    FeatureFlags.tipCelebration = true;
    FeatureFlags.arsbCardQueue = true;
    FeatureFlags.offlineActionQueue = true;
    FeatureFlags.autoArrive = true;
    FeatureFlags.atDestinationPrompt = true;
    FeatureFlags.tripCompleteCountUp = true;
    FeatureFlags.todayTicker = true;
    expect(FeatureFlags.arsbVoiceCheckin, isTrue);
    expect(FeatureFlags.driveReport, isTrue);
    expect(FeatureFlags.tipCelebration, isTrue);

    FeatureFlags.resetForTests();
    expect(FeatureFlags.arsbVoiceCheckin, isFalse);
    expect(FeatureFlags.driveReport, isFalse);
    expect(FeatureFlags.tipCelebration, isFalse);
    expect(FeatureFlags.arsbCardQueue, isFalse);
    expect(FeatureFlags.offlineActionQueue, isFalse);
    expect(FeatureFlags.autoArrive, isFalse);
    expect(FeatureFlags.atDestinationPrompt, isFalse);
    expect(FeatureFlags.tripCompleteCountUp, isFalse);
    expect(FeatureFlags.todayTicker, isFalse);
  });
}
