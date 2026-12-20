import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('notification, message, and call sound assets are bundled', () async {
    for (final asset in [
      RidenSnackbar.notificationSoundAsset,
      RidenSnackbar.messageSoundAsset,
      RidenSnackbar.callSoundAsset,
      RidenSnackbar.successSoundAsset,
      RidenSnackbar.errorSoundAsset,
      RidenSnackbar.warningSoundAsset,
      RidenSnackbar.goOnlineSoundAsset,
      RidenSnackbar.goOfflineSoundAsset,
      RidenSnackbar.rideCancelledSoundAsset,
      RidenSnackbar.attentionSoundAsset,
      RidenSnackbar.statusUpdateSoundAsset,
      RidenSnackbar.tipSoundAsset,
      RidenSnackbar.safetyCheckinSoundAsset,
      RidenSnackbar.zoneSoundAsset,
    ]) {
      final data = await rootBundle.load('assets/$asset');
      expect(data.lengthInBytes, greaterThan(0), reason: asset);
    }
  });

  test('every alert has its own sound; the trip request keeps its ringtone', () {
    final assets = [
      RidenSnackbar.notificationSoundAsset,
      RidenSnackbar.messageSoundAsset,
      RidenSnackbar.callSoundAsset,
      RidenSnackbar.successSoundAsset,
      RidenSnackbar.errorSoundAsset,
      RidenSnackbar.warningSoundAsset,
      RidenSnackbar.goOnlineSoundAsset,
      RidenSnackbar.goOfflineSoundAsset,
      RidenSnackbar.rideCancelledSoundAsset,
      RidenSnackbar.attentionSoundAsset,
      RidenSnackbar.statusUpdateSoundAsset,
      RidenSnackbar.tipSoundAsset,
      RidenSnackbar.safetyCheckinSoundAsset,
      RidenSnackbar.zoneSoundAsset,
      'sounds/ride_request.mp3',
    ];
    expect(assets.toSet().length, assets.length);
  });

  test('push sounds match the in-app attention / update sounds', () async {
    for (final pair in [
      ['assets/sounds/attention.wav', 'assets/sounds/riden_soft_alert.wav'],
      ['assets/sounds/status_update.wav', 'assets/sounds/riden_soft_notification.wav'],
    ]) {
      final a = (await rootBundle.load(pair[0])).buffer.asUint8List();
      final b = (await rootBundle.load(pair[1])).buffer.asUint8List();
      expect(a, b, reason: pair.join(' vs '));
    }
  });
}
