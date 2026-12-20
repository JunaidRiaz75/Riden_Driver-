import CarPlay
import Foundation
import MapKit

/// The CarPlay live map (2026-11-27): Apple's map via CPPointOfInterestTemplate
/// — the one map a driving-task app may show — with a "You" pin and the ride's
/// pickup or drop-off. See CarPlaySceneDelegate for the screens it replaces
/// and docs/CAR_SCREENS.md ("In-car map").
extension CarPlaySceneDelegate: CPPointOfInterestTemplateDelegate {

    /// Shows the phase on the map; false when there is nothing to put on it
    /// yet (no fix and no ride point), so the text screen is used instead.
    func renderMap() -> Bool {
        let bridge = CarBridge.shared
        let phase = bridge.phase
        let you = coordinate("driverLat", "driverLng")
        let target = bridge.str("targetLabel").isEmpty ? nil : coordinate("targetLat", "targetLng")
        if you == nil && target == nil { return false }
        // A new phase gets a new template: one updated in place keeps its
        // camera, so the drop-off stayed off-screen when the trip started.
        let phaseChanged = phase != mapPhase
        if phaseChanged { pickedPin = nil; mapPhase = phase }

        let buttons = cardButtons()
        var pins: [CPPointOfInterest] = []
        if let target {
            pins.append(pin(at: target, card: targetCard(), image: targetImage(), buttons: buttons))
        }
        // A request also shows where the trip ends, so the map frames the
        // whole ride (no route line: the template can't draw one).
        if phase == "offer", target != nil, let drop = coordinate("dropLat", "dropLng") {
            pins.append(pin(at: drop, card: dropCard(), image: dropImage(), buttons: buttons))
        }
        if let you, showsYouRow(hasTarget: target != nil) {
            pins.append(pin(at: you, card: youCard(), image: youImage(), buttons: buttons))
        }
        let selected = pins.isEmpty ? NSNotFound : min(pickedPin ?? 0, pins.count - 1)
        let title = mapTitle()

        let key = pinsKey(pins)
        if !phaseChanged, let t = mapTemplate, interfaceController?.rootTemplate === t {
            if t.title != title { t.title = title }
            if key != mapPinsKey { t.setPointsOfInterest(pins, selectedIndex: selected) }
            setBarButtons(on: t)
        } else {
            let t = CPPointOfInterestTemplate(title: title, pointsOfInterest: pins,
                                              selectedIndex: selected)
            t.pointOfInterestDelegate = self
            setBarButtons(on: t)
            mapTemplate = t
            interfaceController?.setRootTemplate(t, animated: false, completion: nil)
        }
        mapPinsKey = key
        if phase == "offer" && offerSecondsLeft() > 0 {
            // The request's countdown (title and Accept), once a second
            // until the offer closes; Dart then pushes the next phase.
            waitTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) {
                [weak self] _ in self?.render()
            }
        } else if phase == "waiting" {
            // The wait time on the pickup card, refreshed every 15 s (a
            // map update per second would redraw the pins constantly).
            waitTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) {
                [weak self] _ in self?.render()
            }
        }
        return true
    }

    private func coordinate(_ latKey: String, _ lngKey: String) -> CLLocationCoordinate2D? {
        let s = CarBridge.shared.state
        guard let lat = (s[latKey] as? NSNumber)?.doubleValue,
              let lng = (s[lngKey] as? NSNumber)?.doubleValue,
              lat != 0 || lng != 0,
              CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: lat, longitude: lng))
        else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    /// Online with no ride. Go Offline is also in the navigation bar, so the
    /// driver doesn't have to open the card. (Tested 2026-11-28: with no pins
    /// the template still draws its panel, empty, so the status row stays —
    /// a driving-task app can't hide the panel; only CPMapTemplate can.)
    var isOnlineIdle: Bool {
        let bridge = CarBridge.shared
        return bridge.phase == "idle" && bridge.isOnline && bridge.connected
    }

    /// The driver's own row everywhere but a request, where the pickup is
    /// the only row (the car's position is Apple's own location puck).
    private func showsYouRow(hasTarget: Bool) -> Bool {
        !(CarBridge.shared.phase == "offer" && hasTarget)
    }

    /// Everything the pins show, to tell a real change from a re-render.
    private func pinsKey(_ pins: [CPPointOfInterest]) -> String {
        let rows = pins.map { p -> String in
            let c = p.location.placemark.coordinate
            return [p.title, p.subtitle ?? "", p.summary ?? "", p.detailSubtitle ?? "",
                    p.primaryButton?.title ?? "", p.secondaryButton?.title ?? "",
                    String(format: "%.5f,%.5f", c.latitude, c.longitude)].joined(separator: "|")
        }
        // Not the selection: the template already shows the driver's tap.
        return rows.joined(separator: "#")
    }

    /// Whole seconds left on the request, 0 with no deadline or once over.
    func offerSecondsLeft() -> Int {
        let deadline = CarBridge.shared.int64("offerDeadlineMs")
        guard deadline > 0 else { return 0 }
        let left = Double(deadline) / 1000 - Date().timeIntervalSince1970
        return left > 0 ? Int(left.rounded(.up)) : 0
    }

    private struct Card {
        var title: String
        var subtitle: String?
        var summary: String?
        /// The opened card's lines when they differ from the list row's.
        var detailSubtitle: String? = nil
        var detailTitle: String? = nil
    }

    private func pin(at c: CLLocationCoordinate2D, card: Card, image: UIImage?,
                     buttons: (CPTextButton?, CPTextButton?)) -> CPPointOfInterest {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: c))
        item.name = card.title
        let p = CPPointOfInterest(location: item, title: card.title,
                                  subtitle: card.subtitle, summary: card.summary,
                                  detailTitle: card.detailTitle ?? card.title,
                                  detailSubtitle: card.detailSubtitle ?? card.subtitle,
                                  detailSummary: card.summary, pinImage: image)
        p.primaryButton = buttons.0
        p.secondaryButton = buttons.1
        return p
    }

    /// The navigation bar title: an SOS in progress, else the screen's notice,
    /// else the phase.
    private func mapTitle() -> String {
        let bridge = CarBridge.shared
        if bridge.bool("sosActive") {
            let t = bridge.str("sosTitle")
            if !t.isEmpty { return t }
        }
        switch bridge.phase {
        case "offer":
            if bridge.bool("requestPhoneCheck") { return "Check your phone to accept" }
            // The countdown is in the bar (setBarButtons): changing the
            // title every second would close a request card the driver opened.
            return titleWithNotice("New request")
        case "to_pickup": return titleWithNotice("To pickup")
        case "waiting": return titleWithNotice("At pickup")
        case "in_ride": return titleWithNotice("On trip")
        case "complete": return "Trip complete"
        default:
            return titleWithNotice("Riden Driver")
        }
    }

    /// The selected pin's two buttons for this phase.
    private func cardButtons() -> (CPTextButton?, CPTextButton?) {
        let bridge = CarBridge.shared
        switch bridge.phase {
        case "offer":
            let check = bridge.bool("requestPhoneCheck")
            // Dart refuses a challenged offer, so "Check phone" never accepts.
            let accept = button(check ? "Check phone" : "Accept", check ? .normal : .confirm) {
                bridge.perform("acceptRide")
            }
            return (accept, button("Decline", .cancel) { bridge.perform("declineRide") })
        case "to_pickup", "waiting", "in_ride":
            let primary = bridge.str("primaryAction")
            let advance = button(primary.isEmpty ? "Next" : primary, .confirm) {
                bridge.perform("advanceRide")
            }
            let nav = bridge.bool("canNavigate")
                ? button("Navigate") { [weak self] in self?.chooseNavApp() } : nil
            return (advance, nav)
        case "complete":
            return (button("Done", .confirm) { bridge.perform("doneTrip") }, nil)
        default:
            let toggle = bridge.isOnline
                ? button("Go Offline") { bridge.perform("goOffline") }
                : button("Go Online", .confirm) { [weak self] in self?.goOnline() }
            return (toggle, nil)
        }
    }

    /// SOS on every screen but the trip summary (trailing); Cancel ride /
    /// End trip early behind "Options" while a ride is live (leading).
    private func setBarButtons(on t: CPPointOfInterestTemplate) {
        let bridge = CarBridge.shared
        var trailing: [CPBarButton] = []
        if bridge.phase != "complete" {
            let active = bridge.bool("sosActive")
            let countdown = bridge.str("sosTitle").hasPrefix("Alerting")
            let label = !active ? "SOS" : (countdown ? "Cancel SOS" : "SOS sent")
            trailing.append(CPBarButton(title: label) { _ in bridge.perform("sendSos") })
        }
        var leading: [CPBarButton] = []
        let left = bridge.phase == "offer" ? offerSecondsLeft() : 0
        if left > 0 {
            // The request's countdown, beside SOS so it stays in view while
            // the request card is open.
            let timer = CPBarButton(title: "\(left) s") { _ in }
            timer.isEnabled = false
            trailing.append(timer)
        }
        var options: [(String, () -> Void)] = []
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
        if isOnlineIdle {
            leading.append(CPBarButton(title: "Go Offline") { _ in bridge.perform("goOffline") })
        }
        if !options.isEmpty {
            leading.append(CPBarButton(title: "Options") { [weak self] _ in
                self?.presentMoreSheet(options)
            })
        }
        t.trailingNavigationBarButtons = trailing
        t.leadingNavigationBarButtons = leading
    }

    /// The ride point's card (pickup or drop-off).
    private func targetCard() -> Card {
        let bridge = CarBridge.shared
        let earning = bridge.str("earning")
        switch bridge.phase {
        case "offer":
            // Row: the amount alone as the title (it no longer wraps), the
            // ETA beside "est. earning", the pickup address on its own line.
            // The opened card adds the rider and the distance.
            let name = bridge.str("passengerName")
            let rating = bridge.str("passengerRating")
            let who = [name.isEmpty ? "New rider" : name, rating.isEmpty ? "" : "★ \(rating)"]
                .filter { !$0.isEmpty }.joined(separator: " ")
            let distance = bridge.str("pickupDistance")
            let eta = bridge.str("pickupEta")
            let away = eta.isEmpty ? (distance.isEmpty ? "" : "\(distance) away") : "\(eta) away"
            let label = earning.isEmpty ? "" : "est. earning"
            // The street line only ("333 Post St, San Francisco, …" →
            // "333 Post St"): the card shows one line and cuts the rest.
            let full = bridge.str("pickupAddress").isEmpty
                ? bridge.str("pickupTitle") : bridge.str("pickupAddress")
            let street = full.split(separator: ",").first
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            let address = street.isEmpty ? full : street
            return Card(title: earning.isEmpty ? "New request" : earning,
                        subtitle: [label, away].filter { !$0.isEmpty }.joined(separator: " · "),
                        summary: address.isEmpty ? nil : "Pickup: \(address)",
                        detailSubtitle: [who, eta, distance].filter { !$0.isEmpty }
                            .joined(separator: " · "),
                        detailTitle: earning.isEmpty ? "New request" : "\(earning) est.")
        case "waiting":
            return Card(title: waitedText(), subtitle: bridge.str("address"),
                        summary: earning.isEmpty ? nil : "Est. earning \(earning)")
        default:
            let label = bridge.str("addressLabel").isEmpty
                ? bridge.str("targetLabel") : bridge.str("addressLabel")
            return Card(title: label.isEmpty ? "Pickup" : label,
                        subtitle: bridge.str("address"),
                        summary: earning.isEmpty ? nil : "Est. earning \(earning)")
        }
    }

    /// The request's drop-off row: the street on its own line, the trip's
    /// length under it.
    private func dropCard() -> Card {
        let bridge = CarBridge.shared
        let full = bridge.str("dropAddress")
        let street = full.split(separator: ",").first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let trip = bridge.str("tripLine")
        return Card(title: street.isEmpty ? "Drop-off" : "Drop-off: \(street)",
                    subtitle: trip.isEmpty ? nil : trip, summary: nil)
    }

    private func dropImage() -> UIImage? {
        UIImage(systemName: "flag.circle.fill")?
            .withTintColor(.systemRed, renderingMode: .alwaysOriginal)
    }

    /// The driver's own pin: status while idle, the summary after a trip.
    private func youCard() -> Card {
        let bridge = CarBridge.shared
        switch bridge.phase {
        case "complete":
            let net = bridge.str("completedNet")
            let tip = bridge.str("completedTip")
            return Card(title: net.isEmpty ? "Trip complete" : net,
                        subtitle: "Your net earnings",
                        summary: tip.isEmpty ? nil : "+ \(tip) tip")
        case "idle":
            let notice = bridge.str("notice")
            let status: String
            if !bridge.connected {
                status = "Open Riden Driver on your phone"
            } else if bridge.isOnline {
                status = "Waiting for requests"
            } else {
                status = notice.isEmpty ? "Go online to get requests" : notice
            }
            let today = bridge.str("todayEarning")
            return Card(title: bridge.isOnline ? "Online" : "Offline", subtitle: status,
                        summary: today.isEmpty ? nil : "Today \(today) net")
        default:
            return Card(title: "You", subtitle: bridge.str("activeSubtitle"), summary: nil)
        }
    }

    private func waitedText() -> String {
        let since = CarBridge.shared.int64("waitingSinceMs")
        guard since > 0 else { return "At pickup" }
        let mins = max(0, Int(Date().timeIntervalSince1970) - Int(since / 1000)) / 60
        return mins < 1 ? "Waiting · just arrived" : "Waiting \(mins) min"
    }

    /// The driver's "You" pin — CarPlay's own system glyph, not a custom icon.
    private func youImage() -> UIImage? {
        UIImage(systemName: "car.circle.fill")?
            .withTintColor(.systemBlue, renderingMode: .alwaysOriginal)
    }

    private func targetImage() -> UIImage? {
        let inRide = CarBridge.shared.phase == "in_ride"
        return UIImage(systemName: inRide ? "flag.circle.fill" : "mappin.circle.fill")?
            .withTintColor(inRide ? .systemRed : .systemGreen, renderingMode: .alwaysOriginal)
    }

    // CPPointOfInterestTemplateDelegate
    func pointOfInterestTemplate(_ pointOfInterestTemplate: CPPointOfInterestTemplate,
                                 didChangeMapRegion region: MKCoordinateRegion) {}

    func pointOfInterestTemplate(_ pointOfInterestTemplate: CPPointOfInterestTemplate,
                                 didSelectPointOfInterest pointOfInterest: CPPointOfInterest) {
        pickedPin = pointOfInterestTemplate.pointsOfInterest
            .firstIndex(where: { $0 === pointOfInterest })
    }
}
