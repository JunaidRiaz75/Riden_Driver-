import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:geolocator/geolocator.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/services/map_cache_service.dart';
import 'package:riden_driver_app/services/smart_routing.dart';
import 'package:riden_driver_app/map/map_types.dart';

/// The driver's continuous position while they are ON DUTY.
///
/// The high-accuracy stream used to run from app launch for the whole
/// process lifetime — signed in or not, online or not — and a permission
/// refused once was never asked for again. It now runs only while the
/// driver is signed in and online (started on go-online / restored-online,
/// stopped on go-offline and sign-out), re-checks the permission every
/// time it starts, and re-arms itself when the app returns to the
/// foreground (the driver may have granted the permission in Settings).
class LocationController extends GetxController with WidgetsBindingObserver {
  StreamSubscription<Position>? _positionSubscription;
  final _currentPosition = Rxn<Position>();
  Worker? _onlineWorker;
  Worker? _loginWorker;
  bool _starting = false;

  Position? get currentPosition => _currentPosition.value;

  /// The latest fix taken while actually driving (real heading, speed over
  /// RoutingHeading.minSpeedKmh). Lets the route request keep the car's
  /// direction while it waits at a light.
  Position? _lastMovingFix;
  Position? get lastMovingFix => _lastMovingFix;

  void _record(Position position) {
    _currentPosition.value = position;
    if (RoutingHeading.isMoving(position)) _lastMovingFix = position;
  }

  /// True while the on-duty stream is live.
  bool get isStreaming => _positionSubscription != null;

  /// Settings for the shared platform position stream.
  ///
  /// Every Geolocator.getPositionStream() caller shares ONE platform stream,
  /// and it keeps the settings of whoever subscribed first. The home map's
  /// own stream (RidenMapView) subscribes with these same settings so the
  /// foreground-service / 1 Hz configuration applies whichever of the two
  /// opens the stream first. Android's default is one fix per 5 s, which
  /// made the car sprint and stop; ask for one a second, like a navigation
  /// app.
  static LocationSettings get streamSettings =>
      defaultTargetPlatform == TargetPlatform.android
      ? AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 2,
          intervalDuration: const Duration(seconds: 1),
          // Keeps location (and the passenger's view of the car) alive when
          // the driver switches to another navigation app or locks the
          // screen: Android stops a plain stream then.
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Riden Driver',
            notificationText: 'Sharing your location for your rides',
            enableWakeLock: true,
            notificationChannelName: 'Location',
          ),
        )
      : AppleSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 2,
          activityType: ActivityType.automotiveNavigation,
          // iOS suspends a plain stream the moment the app is left, which
          // froze the car on the passenger's map when the driver opened
          // Waze or Google Maps. UIBackgroundModes already lists location.
          allowBackgroundLocationUpdates: true,
          pauseLocationUpdatesAutomatically: false,
          showBackgroundLocationIndicator: true,
        );

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    if (Get.isRegistered<AuthController>()) {
      final auth = Get.find<AuthController>();
      _onlineWorker = ever(auth.isOnline, (bool online) => _sync());
      _loginWorker = ever(auth.isLoggedIn, (bool loggedIn) {
        if (loggedIn) {
          // Seed the map (and the HOS go-online position) with one fix.
          refreshLocation();
        }
        _sync();
      });
      // A session restored from disk is already online when this runs.
      auth.ready.then((_) => _sync());
    }
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _onlineWorker?.dispose();
    _loginWorker?.dispose();
    stop();
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back in the foreground: the driver may have just granted (or revoked)
    // the location permission in Settings — re-check and re-arm.
    if (state == AppLifecycleState.resumed) _sync();
  }

  bool get _shouldStream {
    if (!Get.isRegistered<AuthController>()) return false;
    final auth = Get.find<AuthController>();
    return auth.isLoggedIn.value &&
        auth.token.value.isNotEmpty &&
        auth.isOnline.value;
  }

  /// Brings the stream in line with the session: running while signed in
  /// and online, stopped otherwise.
  void _sync() {
    if (_shouldStream) {
      if (!isStreaming) start();
    } else {
      stop();
    }
  }

  /// Starts the on-duty stream (no-op if already running). Re-checks the
  /// location service and permission each time, so a refusal is retried on
  /// the next go-online instead of silencing location for the whole process.
  Future<void> start() async {
    if (isStreaming || _starting) return;
    _starting = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        debugPrint('Location services are disabled.');
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          debugPrint('Location permissions are denied.');
          return;
        }
      }
      if (permission == LocationPermission.deniedForever) {
        debugPrint('Location permissions are permanently denied.');
        return;
      }
      // The driver went offline (or signed out) while we were asking.
      if (!_shouldStream || isStreaming) return;

      _positionSubscription =
          Geolocator.getPositionStream(locationSettings: streamSettings).listen(
            onStreamFix,
            onError: (Object e) {
              debugPrint('Location stream error: $e');
            },
          );
    } catch (e) {
      debugPrint('Could not start location stream: $e');
    } finally {
      _starting = false;
    }
  }

  /// One fix from the on-duty stream: remember it and keep the cached
  /// location current. It does NOT draw the car. geolocator hands every
  /// listener the same platform stream, so the map view (off a ride) and
  /// TrackingService (on a ride) get this fix too and glide the car to it —
  /// and that glide's ticks are what move the follow camera. Placing the car
  /// here as well (setDriverCarMarkerAtExactLocation stops the glide) froze
  /// the camera whenever this listener ran after theirs, which it does after
  /// a Go Online tap: the car hopped once a second and drove off the screen.
  @visibleForTesting
  void onStreamFix(Position position) {
    _record(position);
    MapCacheService().updateLocation(
      LatLng(position.latitude, position.longitude),
    );
  }

  /// Stops the on-duty stream. Idempotent; called on go-offline and sign-out.
  void stop() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _lastMovingFix = null;
  }

  /// One fix on demand — used to seed the map after sign-in and to get a
  /// position for the HOS go-online call when the stream hasn't produced one.
  Future<void> refreshLocation() async {
    try {
      Position position = await Geolocator.getCurrentPosition();
      _record(position);
      final location = LatLng(position.latitude, position.longitude);
      MapCacheService().updateLocation(location);
      unawaited(
        MapCacheService().setDriverCarMarkerAtExactLocation(
          location,
          heading: position.heading >= 0 ? position.heading : 0,
        ),
      );
    } catch (e) {
      debugPrint('Error refreshing location: $e');
    }
  }
}
