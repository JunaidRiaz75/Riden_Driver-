import 'dart:async';

import 'package:riden_driver_app/map/mapbox_config.dart';

/// Runs before every test file: tests use no Mapbox token (see
/// [MapboxConfig.disableForTests]), whatever token the app has built in.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  MapboxConfig.disableForTests();
  await testMain();
}
