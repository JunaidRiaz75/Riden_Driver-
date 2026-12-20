# CarPlay & Android Auto screens (Phase K Item 6)

Template UI only, one screen at a time, built to be read at a glance. There is
no free text, no long lists, and each screen has one or two big actions. Both
platforms render the same state machine: `CarBridgeService.carState` in
`lib/services/car_bridge.dart`, pushed over the `riden/car` MethodChannel.

| File | Role |
|---|---|
| `lib/services/car_bridge.dart` | state builder, phase logic, `CarActions` (the gates) |
| `lib/services/offer_risk_gate.dart` | risk-challenge gate shared by the phone and the car |
| `lib/models/ride_completion.dart` | net + tip from the complete / end-early response |
| `android/.../RidenCarAppService.kt`, `CarBridge.kt` | Android Auto screens |
| `ios/Runner/CarPlaySceneDelegate.swift`, `CarBridge.swift` | CarPlay screens |

## Screens (`phase`)

| phase | Shows | Actions |
|---|---|---|
| `idle` | Online / Offline, the refusal notice while offline, **today's net** (`EarningController.todayEarning`) | Go Online / Go Offline |
| `offer` | **net estimate** (`driver_offer.estimated_driver_earning`, else "—"), first name + ★ rating when the offer carries them, pickup distance · ETA | Accept / Decline |
| `to_pickup` | pickup address, est. earning | Arrived, Navigate, Cancel ride (Ride options) |
| `waiting` | live wait timer (CarPlay m:ss each second; Android whole minutes, refreshed every 15 s), pickup address | Start Ride, Cancel ride (Ride options) |
| `in_ride` | drop-off address, est. earning | Complete Ride, Navigate, End trip early (Ride options) |
| `complete` | **net earnings** as the largest text (CarPlay: the template title; Android: the MessageTemplate body), + tip when > 0 | Done |

- **Cancel / End early:** `canCancel` (driver_assigned / driver_arrived) and `canEndEarly` (started) are never both true. Each opens a reason chooser with the phone's reasons. On CarPlay, where Navigate is also shown, ride options are behind **More**; Android Auto uses a **More** action and a list template.
- **SOS:** every screen except the trip summary keeps the silent SOS. On Android it sits in the action strip; on CarPlay it is a button. The flow is unchanged: a 3 s countdown on the phone, tap again to cancel, nothing is dialled.
- **Phone-only:** photo verification, chat, settings, the pickup PIN and the risk challenge all need typed input or the camera. For these the car shows one line (`notice` / `actionNotice`, e.g. "Can't go online: take a quick selfie on your phone", "Check your phone").
- **Money (Amendment 3):** the car shows only the driver's own money: the net estimate, today's net, and settled net + tip. It never shows the passenger fare, the gross or the commission. `test/car_screens_test.dart` pushes a payload full of fare sentinels through every phase. `earningsHidden` (the phone's privacy toggle) is not applied, because the spec asks for earnings on the car screen.
- **Passenger name / rating before accept:** today's offers carry no passenger block (recon 6a), so the car shows "New rider" with no rating. The fields appear as soon as the backend adds `passenger.name` / `passenger.rating` to offers. That is a product decision (recon 6f-3).

## Actions (native → Dart) and the shared gates

| method | Path |
|---|---|
| `goOnline` | The phone's gates in the phone's order: "Vehicle Required" (`AuthController.needsVehicleForOnline`) → verification approved (`ensureApprovedForOnline`) → email gate → **server gate** `POST /driver-rides/presence/online` (HOS / vehicle / photo-check refusals become the one-line `notice`). Only after it passes does the app start the heartbeat, mark the driver online and start polling. Like the phone, the car never PATCHes the vehicle's own active flag (it used to activate it here and deactivate it on Go Offline, re-activating a car the driver had switched off). |
| `goOffline` | Online flag off, polling stopped, duty session closed (`HosApi.endDuty`), as the phone's Go Offline. |
| `acceptRide` | **Risk challenge first** (`OfferRiskGate.needsChallenge`, the same set the phone's `RiskChallengeGate` writes to). If a challenge is pending, nothing is accepted: the screen reads "Check your phone to accept" and Accept becomes "Check phone". Otherwise the call is `BookingController.acceptAvailableRide` (the phone's call), and HomeScreen follows to the pickup (`CarBridgeService.onCarAccepted`). |
| `declineRide` | `BookingController.declineRide` (`POST /driver-rides/{id}/decline`, as the phone's X), HomeScreen drops the request (`onCarDeclined`), and polling resumes. |
| `advanceRide` | arrived → started (the PIN prompt opens on the phone) → complete. On a failure the screen shows "Check your phone". |
| `cancelRide`, `endTripEarly` | Argument: the reason string. `BookingController.cancelRide` (before start) / `endRideEarly` (after start), as the phone's popups; HomeScreen follows (`onCarCancelled` / `onCarEndedEarly`). Reply: `null` on success, else a String the car shows (also put in `actionNotice`). |
| `navigate` | Returns `{lat, lng, label}`: the phone's tracked target (curb point / next stop) when there is one, else pickup / drop-off. Android: `CarContext.startCarApp(ACTION_NAVIGATE, geo:0,0?q=lat,lng)` hands off to the car's default nav app. CarPlay: an action sheet for Apple Maps / Google Maps / Waze, opened with `scene.open(url)` (falls back to Apple Maps). |
| `sendSos`, `doneTrip`, `refresh` | silent SOS; clear the summary; re-push + refresh today's earnings when a car screen connects |

Server-side enforcement of the risk challenge at accept is still the real backstop (recon 6c). Confirm it before `ARSB_UI_RISK_CHALLENGE` goes on.

## In-car map (CarPlay, 2026-11-27)

A driving-task app may not draw its own map: `CPMapTemplate` and a custom base view need the navigation entitlement. It **may** use `CPPointOfInterestTemplate`, which shows Apple's map with pins (WWDC22 "Get more mileage out of your app with CarPlay": Point of Interest is listed for driving task, Map is not). So CarPlay now shows that map on every phase as soon as the phone has a location fix:

- Pins: **You** (`driverLat`/`driverLng`, the phone's last fix) and the ride point (`targetLat`/`targetLng`/`targetLabel`): the pickup for offer / to pickup / waiting, the drop-off on trip. 0/0 = no pin.
- The selected pin's card has the phase's two buttons (Go Online/Offline; Accept/Decline; Arrived, Start Ride, Complete Ride + Navigate; Done). SOS is the trailing bar button and Cancel ride / End trip early are under **Options**, the leading bar button.
- The phone re-pushes the fix when the driver has moved ≥ 25 m, or any move after 15 s, and never more than once every 3 s (`CarBridgeService.locationWorthPushing`). The map template is updated in place, not rebuilt.
- With no fix and no ride point, the text screens above are shown.
- **Request card (2026-11-28):** one row only (no You row; the car is Apple's location puck). Row: the amount alone (`$14.20`), `est. earning · 2 min away`, `Pickup: <street>` (the address up to its first comma, so it isn't cut). Opened card: `$14.20 est.`, `Sam ★ 4.9 · 2 min · 0.4 km`, the pickup line, Accept / Decline.
- **Drop-off on a request:** a second pin (red flag, `dropLat`/`dropLng`) and row `Drop-off: <street>` / `2.1 km · 9 min trip` (`tripLine`, parts the server didn't send are left out), with the same Accept / Decline. Apple's map frames both pins. No route line: `CPPointOfInterestTemplate` can't draw one (that needs `CPMapTemplate` and the navigation entitlement).
- **Countdown:** `offerDeadlineMs` (the server's `ride_offer` window, else 10 s from when the car first saw the offer, fixed per ride) is shown as a disabled `N s` bar button beside SOS, ticking each second. Not in the title or the buttons: changing either, or re-setting the pins, closes a card the driver has open — so the pins are only re-set when what they show changes (`mapPinsKey`).
- **Online, no ride:** Go Offline is also a leading bar button. The panel can't be hidden: with no pins `CPPointOfInterestTemplate` still draws it, empty (checked in the simulator), so it keeps the Online / Waiting for requests row.
- **Go Online refused** (no vehicle, verification pending, email, outside the area): an alert says why. Dart pushes the state un-debounced before replying so the reason is there.
- Still no route line and no turn-by-turn: "Navigate" hands the leg off to Apple Maps, Google Maps or Waze. A full Mapbox map like the phone's would need Apple's navigation entitlement.

Android Auto has no map (`NavigationTemplate` / `MapWithContentTemplate` need the NAVIGATION category), but its request screen matches CarPlay's (2026-11-28): rows `$14.20` / `est. earning · 2 min away`, `Pickup: <street>`, `Drop-off: <street>` / `2.1 km · 9 min trip`, then the rider + distance (last, so a host with a lower pane-row limit drops it first); the title counts down `New request · N s` once a second (a same-shape refresh) from `offerDeadlineMs`. Go Online refused shows a toast with the reason; the idle row switches Offline → Online by itself.

## Android category: kept as POI

- The dependency is `androidx.car.app:app:1.4.0`. The public `CarAppService` reference lists NAVIGATION, POI, IOT, WEATHER, MESSAGING, CALLING, MEDIA, SETTINGS, FEATURE_CLUSTER and CHARGING / PARKING (deprecated in favour of POI). There is **no `CATEGORY_DRIVING_DISTRIBUTION`**, so the manifest keeps `androidx.car.app.category.POI` (unchanged).
- What's needed: confirm with Google Play (the Android for Cars app quality / category review) which category a ride-hail *driver* app should declare. POI may be rejected at review. If Google publishes a new category, bump `androidx.car.app` to the version that defines it, change the intent-filter category, and re-check which templates that category allows.
- `RidenCarAppService.createHostValidator` allows all hosts only in debuggable builds (for local DHU testing); release builds use the car-app library's host allowlist. Verify this against the supported Android Auto / Android Automotive hosts before release.

## CarPlay entitlement

`Runner.entitlements` currently requests `com.apple.developer.carplay-driving-task`. The entitlement must also be granted to the Apple Developer team and included in the provisioning profile used to sign a device build; the repository setting alone does not grant it.

If Apple has not granted the capability to the team and bundle id, contact the account holder to request it:

1. Go to developer.apple.com → Contact → CarPlay ("Request CarPlay entitlement" form, https://developer.apple.com/contact/carplay/) and sign in as the Account Holder.
2. Choose the **Driving Task** category. Describe the app: a ride-hail driver app with go online, accept / decline offers, arrive / start / complete trips and a silent SOS, all template-based, no video and no free text, navigation handed off to Apple Maps / Google Maps / Waze. Give the bundle id `com.riden.driver` (check against the Xcode target).
3. After approval, enable CarPlay on the App ID, regenerate the provisioning profiles, and restore the two commented lines in `Runner.entitlements`.
4. Until then, develop in the Xcode Simulator: I/O → External Displays → CarPlay. The simulator does not require the entitlement for the scene to appear. If it doesn't show, add the key to a Debug-only entitlements file.

## Test plan

**Automated:** `flutter test test/car_screens_test.dart test/car_bridge_test.dart test/car_sos_test.dart test/go_online_gate_test.dart test/driver_fare_visibility_test.dart`.

**Android Auto: Desktop Head Unit (DHU)**
1. SDK Manager → install "Android Auto Desktop Head Unit Emulator". On the phone: Android Auto → tap the version 10× → Developer settings → **Start head unit server**. Allow "Unknown sources".
2. `adb forward tcp:5277 tcp:5277` → `$ANDROID_HOME/extras/google/auto/desktop-head-unit`.
3. Open Riden Driver on the phone (the Flutter engine must be running) and walk the screens:
   - offline idle shows today's net;
   - Go Online with a refused vehicle shows the notice and the vehicle stays inactive (check the console);
   - an offer shows the estimate, distance and ETA;
   - Decline makes the offer go to the next driver;
   - with `--dart-define=ARSB_UI_RISK_CHALLENGE=true` and a `risk_action: challenge` offer, Accept reads "Check phone" and nothing is accepted; verify on the phone, then accept from the car;
   - Arrived starts the wait timer; Ride options can cancel before start or end the trip early after start, with the same reason lists as the phone;
   - Navigate opens Google Maps / Waze on the DHU;
   - Start Ride (in a PIN market the prompt appears on the phone), then Complete Ride shows the net + tip summary, and Done returns to idle;
   - SOS on every active screen;
   - run a full ride: no "too many templates" host error.
4. Test on a real head unit as well, because the template refresh and step limits vary by host.

**CarPlay: Xcode Simulator → I/O → External Displays → CarPlay**, then the same walk. Navigate opens the action sheet, and Apple Maps opens on the CarPlay screen. Google Maps and Waze need their apps installed on a device.

## Verification status

- **Dart:** the shared car-state/action tests and analyzer pass.
- **Android:** the debug APK built and launched on the Pixel Tablet emulator, and the release APK builds with the Kotlin car service. These verify app compilation and the phone app only; Android Auto still needs a DHU run and a real-head-unit check using the test plan above.
- **CarPlay:** not built or run in the current Windows environment (Xcode and the CarPlay simulator are unavailable). Verify the Swift target, provisioning entitlement, CarPlay simulator, and a real device on macOS before release.
