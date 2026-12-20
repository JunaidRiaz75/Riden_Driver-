# Android direct APK updates

The Android update prompt is part of the existing client-flags update gate.
For direct distribution, host each signed release APK at an HTTPS URL and add
these fields to the API's `GET /config/client-flags` response:

```json
{
  "latest_versions": {
    "driver_android": "1.0.1"
  },
  "min_supported_versions": {
    "driver_android": "1.0.0"
  },
  "driver_android_apk_url": "https://downloads.example.com/riden/driver-1.0.1.apk"
}
```

`latest_versions` triggers the dismissible update banner. Setting
`min_supported_versions` above an installed version makes the update prompt
blocking. `driver_android_apk_url` must be an absolute HTTPS URL; invalid or
non-HTTPS values are ignored. When omitted, the Android prompt retains its
Google Play link.

Tapping Update opens the APK URL in the user's browser. Android may ask the
user to allow that browser to install unknown apps; the app does not silently
install APKs and does not request `REQUEST_INSTALL_PACKAGES`.

For each release:

1. Keep the existing Android application ID and sign the APK with the same
   release keystore.
2. Increase the version in `pubspec.yaml` (including the build number), then
   build with `flutter build apk --release`.
3. Upload the resulting APK to the HTTPS host.
4. Update `latest_versions.driver_android` and `driver_android_apk_url` in the
   client-flags response. Keep `min_supported_versions.driver_android` at the
   lowest version you still support.

The client compares dotted version names, so publish a new version name for
each update even if only the Android build number changed. Ensure the APK URL
serves the APK directly and that the server permits downloads from driver
devices.
