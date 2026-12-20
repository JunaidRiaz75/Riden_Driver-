import Flutter
import Foundation

/// Shared state + channel between the Flutter engine and the CarPlay scene.
/// Flutter pushes driver/ride state via the `riden/car` channel; the CarPlay
/// scene renders it and invokes actions back through the same channel.
/// Contract: docs/CAR_SCREENS.md, built by CarBridgeService.carState.
final class CarBridge {
    static let shared = CarBridge()
    private init() {}

    private var channel: FlutterMethodChannel?

    /// Latest state pushed from Dart (see CarBridgeService for the contract).
    private(set) var state: [String: Any] = [:]

    /// Called by the CarPlay scene to re-render when state changes.
    var onStateChanged: (() -> Void)?

    func setup(messenger: FlutterBinaryMessenger) {
        let ch = FlutterMethodChannel(name: "riden/car", binaryMessenger: messenger)
        ch.setMethodCallHandler { [weak self] call, result in
            guard let self else { return result(FlutterMethodNotImplemented) }
            if call.method == "state" {
                self.state = call.arguments as? [String: Any] ?? [:]
                DispatchQueue.main.async { self.onStateChanged?() }
                result(nil)
            } else {
                result(FlutterMethodNotImplemented)
            }
        }
        channel = ch
    }

    /// Whether the Flutter engine has set up the channel.
    var connected: Bool { channel != nil }

    /// Invoke a driver action in Flutter (goOnline / goOffline / acceptRide /
    /// declineRide / advanceRide / sendSos / doneTrip / refresh). Completion
    /// receives success as reported by Dart. cancelRide / endTripEarly go
    /// through [performReasonAction], which keeps Dart's failure message.
    func perform(_ action: String, completion: ((Bool) -> Void)? = nil) {
        call(action) { reply in completion?((reply as? Bool) ?? false) }
    }

    /// Like [perform] but hands back Dart's raw reply (`navigate` returns a
    /// {lat, lng, label} map, or nil).
    func call(_ action: String, completion: @escaping (Any?) -> Void) {
        guard let channel else { completion(nil); return }
        channel.invokeMethod(action, arguments: nil) { (reply: Any?) in
            if reply is FlutterError || (reply as AnyObject) === FlutterMethodNotImplemented {
                completion(nil)
            } else {
                completion(reply)
            }
        }
    }

    /// cancelRide / endTripEarly: sends [reason] as the call's arguments.
    /// Dart replies nil on success or a String saying why it failed, so the
    /// car can tell the driver instead of dismissing either way.
    /// (From roomi khan's 8e4a4b6.)
    func performReasonAction(_ action: String, reason: String,
                             completion: @escaping (String?) -> Void) {
        guard let channel else { completion("Open Riden Driver on your phone"); return }
        channel.invokeMethod(action, arguments: reason) { (reply: Any?) in
            if reply is FlutterError || (reply as AnyObject) === FlutterMethodNotImplemented {
                completion("Check your phone")
            } else {
                completion(reply as? String)
            }
        }
    }

    var canCancel: Bool { bool("canCancel") }
    var canEndEarly: Bool { bool("canEndEarly") }
    var phase: String { let p = str("phase"); return p.isEmpty ? "idle" : p }
    var isOnline: Bool { bool("online") }
    func bool(_ key: String) -> Bool { state[key] as? Bool ?? false }
    func str(_ key: String) -> String { state[key] as? String ?? "" }
    func int64(_ key: String) -> Int64 { (state[key] as? NSNumber)?.int64Value ?? 0 }
}
