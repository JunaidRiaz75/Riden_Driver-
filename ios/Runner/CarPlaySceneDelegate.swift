import CarPlay
import Foundation

/// CarPlay entry point (driving-task template app, Phase K Item 6).
///
/// LIVE MAP (2026-11-27): as soon as the phone has a location fix, every
/// phase is shown on a CPPointOfInterestTemplate — Apple's map, the one map
/// a driving-task app may show (it can't draw its own base map) — with a
/// "You" pin for the driver, plus the pickup (offer / to pickup / waiting)
/// or the drop-off (on trip). The phase's buttons sit on the selected pin's
/// card (two at most); SOS and ride options are in the navigation bar. Until
/// the phone has a fix the screens below are shown as text.
///
/// One screen per ride phase, driven by the `phase` key that
/// CarBridgeService pushes:
///
///   idle       Go Online / Go Offline + today's net earnings
///   offer      net estimate, first name + rating, pickup distance / ETA,
///              Accept / Decline ("Check phone" when the offer needs the
///              phone's risk challenge; Dart never accepts it from here)
///   to_pickup  pickup address, Arrived, Navigate (hand-off to a nav app)
///   waiting    live wait timer, Start Ride
///   in_ride    drop-off address, Complete Ride, Navigate
///   complete   net earnings (+ tip) as the title, Done
///
/// Cancel ride (before the trip starts) and End trip early (after) open a
/// reason sheet with the phone's reasons; a refusal is shown, never dropped
/// (from roomi khan's 8e4a4b6). A CPInformationTemplate holds three buttons,
/// so when a screen also has Navigate both go behind "More".
///
/// Money is always the driver's own, never the rider's fare. The silent SOS
/// ("Emergency — alert Riden": 3 s countdown on the phone, tap again to
/// cancel, nothing is dialled) is an action on every screen but the trip
/// summary. Photo checks, chat and settings stay on the phone.
class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    var interfaceController: CPInterfaceController?
    private weak var scene: CPTemplateApplicationScene?
    var waitTimer: Timer?
    private weak var shownWaiting: CPInformationTemplate?
    // Live map state (used by CarPlayMapScreen.swift).
    /// The live map while it is the root (updated in place, so the map
    /// doesn't reload on every state push).
    var mapTemplate: CPPointOfInterestTemplate?
    /// The pin the driver tapped, kept while the phase stays the same.
    var pickedPin: Int?
    var mapPhase = ""
    /// What the map's pins last showed: they are only re-set when it changes,
    /// because re-setting closes a card the driver has open (the request's
    /// countdown ticks in the title and bar instead).
    var mapPinsKey = ""

    // The phone's reason lists (home.dart's ReasonPopup for Cancel Ride and
    // Drop Off Early): same wording, same values the backend receives.
    static let cancelReasons = [
        "Passenger emergency", "Vehicle breakdown", "Safety concerns", "Other",
    ]
    static let endEarlyReasons = ["Passenger request", "Emergency", "Other"]

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.scene = scene
        self.interfaceController = interfaceController
        CarBridge.shared.onStateChanged = { [weak self] in self?.render() }
        render()
        // Fresh state and today's figure for the first frame.
        CarBridge.shared.perform("refresh")
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        stopWaitTimer()
        self.interfaceController = nil
        self.scene = nil
        CarBridge.shared.onStateChanged = nil
    }

    // MARK: - Rendering

    func render() {
        let bridge = CarBridge.shared
        let template: CPInformationTemplate
        stopWaitTimer()
        if renderMap() { return }
        mapTemplate = nil
        switch bridge.phase {
        case "offer": template = offerTemplate()
        case "to_pickup": template = activeTemplate(title: "To pickup", primary: "Arrived")
        case "waiting": template = waitingTemplate()
        case "in_ride": template = activeTemplate(title: "On trip", primary: "Complete Ride")
        case "complete": template = completeTemplate()
        default: template = idleTemplate()
        }
        // Replacing the root never grows the stack (CarPlay's depth limit
        // only applies to pushes). An open nav sheet is dismissed with it.
        interfaceController?.setRootTemplate(template, animated: false, completion: nil)
    }

    func titleWithNotice(_ fallback: String) -> String {
        let n = CarBridge.shared.str("actionNotice")
        return n.isEmpty ? fallback : n
    }

    private func item(_ title: String, _ detail: String? = nil) -> CPInformationItem {
        CPInformationItem(title: title.isEmpty ? " " : title,
                          detail: (detail ?? "").isEmpty ? nil : detail)
    }

    func button(_ title: String, _ style: CPTextButtonStyle = .normal,
                        _ action: @escaping () -> Void) -> CPTextButton {
        CPTextButton(title: title, textStyle: style) { _ in action() }
    }

    /// The silent SOS: "SOS" until an alert is live, then its state.
    private func sosButton() -> CPTextButton {
        let bridge = CarBridge.shared
        let title = bridge.bool("sosActive") ? bridge.str("sosTitle") : "SOS"
        return button(title.isEmpty ? "SOS" : title, .cancel) {
            bridge.perform("sendSos")
        }
    }

    private func idleTemplate() -> CPInformationTemplate {
        let bridge = CarBridge.shared
        let notice = bridge.str("notice")
        let status: String
        if !bridge.connected {
            status = "Open Riden Driver on your phone"
        } else if bridge.isOnline {
            status = "Waiting for requests"
        } else {
            status = notice.isEmpty ? "Go online to get requests" : notice
        }
        var items = [item(bridge.isOnline ? "Online" : "Offline", status)]
        let today = bridge.str("todayEarning")
        if !today.isEmpty { items.append(item("Today  \(today)", "Your net earnings")) }
        let toggle = bridge.isOnline
            ? button("Go Offline") { bridge.perform("goOffline") }
            : button("Go Online", .confirm) { [weak self] in self?.goOnline() }
        return CPInformationTemplate(title: "Riden Driver", layout: .leading,
                                     items: items, actions: [toggle, sosButton()])
    }

    private func offerTemplate() -> CPInformationTemplate {
        let bridge = CarBridge.shared
        let name = bridge.str("passengerName")
        let rating = bridge.str("passengerRating")
        let who = [name, rating.isEmpty ? "" : "★ \(rating)"]
            .filter { !$0.isEmpty }.joined(separator: "  ")
        let pickup = [bridge.str("pickupDistance"), bridge.str("pickupEta")]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let earning = bridge.str("earning")
        let phoneCheck = bridge.bool("requestPhoneCheck")
        let items = [
            item(earning.isEmpty ? "—" : earning, "Your est. earning"),
            item(who.isEmpty ? "New rider" : who, bridge.str("pickupTitle")),
            item(pickup.isEmpty ? "Pickup" : "\(pickup) to pickup"),
        ]
        // Dart refuses a challenged offer, so "Check phone" never accepts.
        let accept = button(phoneCheck ? "Check phone" : "Accept",
                            phoneCheck ? .normal : .confirm) {
            bridge.perform("acceptRide")
        }
        let decline = button("Decline", .cancel) { bridge.perform("declineRide") }
        let title = phoneCheck ? "Check your phone to accept" : titleWithNotice("New request")
        return CPInformationTemplate(title: title, layout: .leading, items: items,
                                     actions: [accept, decline, sosButton()])
    }

    private func activeTemplate(title: String, primary: String) -> CPInformationTemplate {
        let bridge = CarBridge.shared
        let earning = bridge.str("earning")
        let items = [
            item(bridge.str("address").isEmpty ? bridge.str("addressLabel") : bridge.str("address"),
                 bridge.str("addressLabel")),
            item(earning.isEmpty ? "—" : earning, "Your est. earning"),
        ]
        var actions = [button(primary, .confirm) { bridge.perform("advanceRide") }]
        actions.append(contentsOf: secondaryButtons())
        actions.append(sosButton())
        return CPInformationTemplate(title: titleWithNotice(title), layout: .leading,
                                     items: items, actions: actions)
    }

    private func waitingTemplate() -> CPInformationTemplate {
        let bridge = CarBridge.shared
        let t = CPInformationTemplate(
            title: titleWithNotice("At pickup"), layout: .leading,
            items: waitingItems(),
            actions: [button("Start Ride", .confirm) { bridge.perform("advanceRide") }]
                + secondaryButtons() + [sosButton()])
        shownWaiting = t
        // Live timer: only the items change, once a second.
        waitTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, let tpl = self.shownWaiting else { return }
            tpl.items = self.waitingItems()
        }
        return t
    }

    private func waitingItems() -> [CPInformationItem] {
        let bridge = CarBridge.shared
        let since = bridge.int64("waitingSinceMs")
        var waited = "At pickup"
        if since > 0 {
            let secs = max(0, Int(Date().timeIntervalSince1970) - Int(since / 1000))
            waited = String(format: "Waiting  %d:%02d", secs / 60, secs % 60)
        }
        return [item(waited, bridge.str("address"))]
    }

    private func stopWaitTimer() {
        waitTimer?.invalidate()
        waitTimer = nil
        shownWaiting = nil
    }

    private func completeTemplate() -> CPInformationTemplate {
        let bridge = CarBridge.shared
        let net = bridge.str("completedNet")
        let tip = bridge.str("completedTip")
        var items = [item("Trip complete", "Your net earnings")]
        if !tip.isEmpty { items.append(item("+ \(tip) tip")) }
        return CPInformationTemplate(
            title: net.isEmpty ? "Trip complete" : net, layout: .leading, items: items,
            actions: [button("Done", .confirm) { bridge.perform("doneTrip") }])
    }

    // MARK: - Navigate / Cancel / End early

    /// The ride screen's middle slot: Navigate, Cancel ride, End trip early —
    /// whichever apply. One goes straight on screen; more than one share a
    /// "More" sheet so the screen stays at three buttons with SOS.
    private func secondaryButtons() -> [CPTextButton] {
        let bridge = CarBridge.shared
        var options: [(String, () -> Void)] = []
        if bridge.bool("canNavigate") {
            options.append(("Navigate", { [weak self] in self?.chooseNavApp() }))
        }
        if bridge.canCancel {
            options.append(("Cancel ride", { [weak self] in
                self?.presentReasonSheet(action: "cancelRide", reasons: Self.cancelReasons,
                                         title: "Cancel ride")
            }))
        }
        if bridge.canEndEarly {
            options.append(("End trip early", { [weak self] in
                self?.presentReasonSheet(action: "endTripEarly", reasons: Self.endEarlyReasons,
                                         title: "End trip early")
            }))
        }
        if options.isEmpty { return [] }
        if options.count == 1 { return [button(options[0].0, .normal, options[0].1)] }
        return [button("More") { [weak self] in self?.presentMoreSheet(options) }]
    }

    func presentMoreSheet(_ options: [(String, () -> Void)]) {
        var actions = options.map { title, run in
            CPAlertAction(title: title, style: title == "Navigate" ? .default : .destructive) {
                [weak self] _ in
                // One presented template at a time: close this one first.
                self?.interfaceController?.dismissTemplate(animated: true) { _, _ in run() }
            }
        }
        actions.append(CPAlertAction(title: "Back", style: .cancel) { [weak self] _ in
            self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
        })
        let sheet = CPActionSheetTemplate(title: "Ride options", message: nil, actions: actions)
        interfaceController?.presentTemplate(sheet, animated: true, completion: nil)
    }

    /// One button per reason. The sheet closes first, then the action is
    /// sent; on success the screen follows the next pushed state, on failure
    /// an alert says why (Dart also puts it in the screen's title).
    func presentReasonSheet(action: String, reasons: [String], title: String) {
        var buttons = reasons.map { reason in
            CPAlertAction(title: reason, style: .default) { [weak self] _ in
                self?.interfaceController?.dismissTemplate(animated: true) { _, _ in
                    CarBridge.shared.performReasonAction(action, reason: reason) { error in
                        guard let error else { return }
                        DispatchQueue.main.async { self?.presentFailureAlert(error) }
                    }
                }
            }
        }
        buttons.append(CPAlertAction(title: "Back", style: .cancel) { [weak self] _ in
            self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
        })
        let sheet = CPActionSheetTemplate(title: title, message: "Why?", actions: buttons)
        interfaceController?.presentTemplate(sheet, animated: true, completion: nil)
    }

    /// Go Online from the car. When Dart refuses (no vehicle, verification
    /// pending, email, outside the area…) the reason is shown as an alert:
    /// on the map the open pin card doesn't redraw, so a refusal used to
    /// look like a dead button.
    func goOnline() {
        CarBridge.shared.perform("goOnline") { [weak self] ok in
            guard !ok else { return }
            DispatchQueue.main.async {
                let notice = CarBridge.shared.str("notice")
                self?.presentFailureAlert(notice.isEmpty
                    ? "Can't go online. Check Riden Driver on your phone." : notice)
            }
        }
    }

    func presentFailureAlert(_ message: String) {
        let ok = CPAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
        }
        let alert = CPAlertTemplate(titleVariants: [message], actions: [ok])
        interfaceController?.presentTemplate(alert, animated: true, completion: nil)
    }

    // MARK: - Navigation hand-off

    /// Apple Maps, Google Maps or Waze on the car screen, to the current leg.
    func chooseNavApp() {
        CarBridge.shared.call("navigate") { [weak self] reply in
            DispatchQueue.main.async {
                guard let self,
                      let t = reply as? [String: Any],
                      let lat = (t["lat"] as? NSNumber)?.doubleValue,
                      let lng = (t["lng"] as? NSNumber)?.doubleValue else { return }
                let ll = String(format: "%.6f,%.6f", lat, lng)
                let apps: [(String, String)] = [
                    ("Apple Maps", "maps://?daddr=\(ll)&dirflg=d"),
                    ("Google Maps", "comgooglemaps://?daddr=\(ll)&directionsmode=driving"),
                    ("Waze", "waze://?ll=\(ll)&navigate=yes"),
                ]
                var actions = apps.map { name, link in
                    CPAlertAction(title: name, style: .default) { [weak self] _ in
                        self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
                        self?.open(link, fallback: apps[0].1)
                    }
                }
                actions.append(CPAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
                    self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
                })
                let label = (t["label"] as? String) ?? "pickup"
                let sheet = CPActionSheetTemplate(title: "Navigate to \(label)",
                                                  message: nil, actions: actions)
                self.interfaceController?.presentTemplate(sheet, animated: true, completion: nil)
            }
        }
    }

    /// Opens [link] on the car screen; Apple Maps when that app isn't there.
    private func open(_ link: String, fallback: String) {
        guard let url = URL(string: link) else { return }
        scene?.open(url, options: nil) { [weak self] ok in
            if !ok, link != fallback, let f = URL(string: fallback) {
                self?.scene?.open(f, options: nil, completionHandler: nil)
            }
        }
    }
}
