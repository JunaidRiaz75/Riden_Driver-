# riden_driver_app

A New Ride hailing App For Users. A Dual Theme App Based On Flutter Framework With Features like Live Tracking, Radar Glow, Searching Engine. In App Chat And call Features. Stay Tuned For Furhter Updates!.....

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Maps (Mapbox)

Maps are Mapbox (`mapbox_maps_flutter`), using Riden's one style
(`mapbox://styles/riden/cmrxbyvbb00c401srd2dfd6ri`; dark theme = its night light
preset). The app's public (`pk.`) access token is built in
(`lib/map/mapbox_config.dart`), so every build shows maps with no extra flags:
Xcode, Android Studio, `flutter run`, store builds. A public token ships inside
the app binary anyway. To try another token for one build:

```sh
flutter run --dart-define=MAPBOX_ACCESS_TOKEN=pk.other_public_token
```

The VS Code "Flutter: Run" task passes `$MAPBOX_ACCESS_TOKEN` from your shell
environment when it is set; unset or empty falls back to the built-in token.
Place search and reverse geocoding use the same token
(Mapbox Search Box / Geocoding v6, see `lib/services/mapbox_web_service.dart`).
