import CoreLocation
import Flutter

/// Exposes CLLocationManager.requestAlwaysAuthorization() to Dart as the
/// `riden/location_permissions` channel's `requestAlwaysAuthorization`
/// method.
///
/// geolocator's own requestPermission() can't reach "Always" on this app:
/// its native handler checks for NSLocationWhenInUseUsageDescription first,
/// and because that key also exists (for the app's other foreground-only
/// location use), it always takes that branch and never calls
/// requestAlwaysAuthorization() — on the first ask or any later one, since
/// it short-circuits once a status is set. This bridge is the one place
/// that actually requests the upgrade, and only does so when it's a real
/// upgrade (already "when in use") rather than the first-ever prompt, which
/// is what Apple's guidelines expect.
final class LocationPermissionBridge: NSObject, CLLocationManagerDelegate {
    static let shared = LocationPermissionBridge()
    private override init() { super.init() }

    private let locationManager = CLLocationManager()
    private var channel: FlutterMethodChannel?

    func setup(messenger: FlutterBinaryMessenger) {
        locationManager.delegate = self
        let ch = FlutterMethodChannel(
            name: "riden/location_permissions", binaryMessenger: messenger)
        ch.setMethodCallHandler { [weak self] call, result in
            guard let self else { return result(FlutterMethodNotImplemented) }
            if call.method == "requestAlwaysAuthorization" {
                // Only escalates an existing "when in use" grant — never the
                // first-ever location prompt, and never re-triggers once the
                // driver is already at "always" or has declined (iOS itself
                // decides whether to show the dialog again).
                if self.locationManager.authorizationStatus == .authorizedWhenInUse {
                    self.locationManager.requestAlwaysAuthorization()
                }
                result(nil)
            } else {
                result(FlutterMethodNotImplemented)
            }
        }
        channel = ch
    }
}
