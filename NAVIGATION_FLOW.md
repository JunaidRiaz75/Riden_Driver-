# Navigation flow: Riden driver app

This is how the app moves from launch to the end of a trip, as the code does it today (2026-10, `phase-j/driver`, stacked on PR #45). Screens are full routes (`Get.off`/`Get.to`). After sign-in almost everything happens inside `HomeScreen` (`lib/home/home.dart`), which switches between `DriverState` values over one live map.

```
Splash ──┬─ signed out ─→ Sign in ─┬─ session ───────────────┐
         │                         └─ mfa_required ─→ Device check ─┤
         │                                                          ↓
         └─ signed in ─→ (refresh profile) ─→ Driver enrolment? ─→ Terms? ─→ Home
                                                                                │
Home (offline) ─ Go Online ─→ online/moving ─ offer ─→ requesting ─ Accept ─→ arriving
   ↑                                                                             │
   │                                         Arrive ─→ (waiting at pickup) ─ Start Ride
   │                                                                             │
   └──── rating ←─ Drop Off Complete ←─ activeRide ←───────────────────────────────┘
            └─→ earnings / drive report (from Home options and the trip detail)
```

## 1. Splash (`lib/splash/splash_screen.dart`)

1. Waits for `AuthController.ready` (the session is read from storage asynchronously).
2. **Signed out**: the full branded splash runs (5 s), then `SignInScreen`.
3. **Signed in**: a short splash (300 ms), then:
   - if the cached `isApproved` is false, `refreshProfile()` asks the server (an admin may have approved the driver while the app was closed);
   - if `needs_driver_onboarding` is set (a passenger account auto-enrolled as a driver), it goes to `DriverEnrollmentScreen` (city and photo) and stops;
   - `_resumeRideState()` calls `fetchActiveBooking()`. A live ride resumes straight into `arriving` (assigned or arrived) or `activeRide` (started);
   - if the terms were re-published with gating and the driver isn't compliant (and there is no live ride), `LegalTermsSheet` blocks until they accept;
   - otherwise `HomeScreen(initialState: resumeState)`.

## 2. Sign-in (`lib/auth/`)

- `SignInScreen`: email and password (`POST /auth/login`), with links to `PhoneLoginScreen` (phone OTP, `OtpVerifyScreen`), `SignupScreen` (`SignupOtpScreen`) and `ForgotPasswordScreen` (then `ResetPasswordScreen`). Social login goes to `/auth/social-login`.
- **Device check.** A login can answer `{mfa_required: true, mfa_type, mfa_token}` or `{mfa_required: true, mfa_methods, mfa_token}` instead of a session for an unrecognized device. `mfa_email_available` adds email as an available method. Phone verification uses Firebase phone auth and `POST /auth/verify-device`. When the driver selects email, the app requests a code from `POST /auth/send-device-email` with `mfa_token`, then submits `mfa_token` + `code` to `POST /auth/verify-device-email`. Only a successful verification establishes the session.
- **Where every path lands:** `goAfterSignIn()` sends the driver to `DriverEnrollmentScreen` when the token response said `needs_driver_onboarding`, otherwise to `HomeScreen`.
- The driver socket (`DriverSocketService`, `/ws/driver/{id}`) connects once a session exists. The JWT goes in the `Authorization: Bearer` header and in `?token=` (older servers read only the query).

## 3. Home: offline to online

`HomeScreen` restores the last online/offline state. A process restart while online restarts polling and the duty heartbeat (`_resumeDutySession`).

**Go Online** (`_handleAction`, `DriverState.offline`):
1. Internet check.
2. **Vehicle guard.** No vehicle means the screen goes to `addNewCar`.
3. **Email gate, only when the server asks for it.** `GoOnlineEmailPolicy` reads `driver_email_required_to_go_online` from the public `GET /config/client-flags`. Only a literal `true` blocks Go Online on an unverified email: it sends a link and opens `EmailVerificationSheet`. `false`, a missing key (older API) or an unreachable server let the driver through, because the server's go-online has no email check. CarPlay/Android Auto `goOnline` (`car_bridge.dart`) applies the same rule.
4. **Hours-of-service and presence.** It gets a GPS fix, then `HosApi.startDuty` calls `POST /driver-rides/presence/online`. A refusal (rest period, verification, photo or no vehicle) is shown as the server worded it. On success the heartbeat starts.
5. The state becomes `online`, then `moving` (searching), with `startAutoAssignPolling()`.

A driver who isn't approved yet sees the registration/compliance flow (`lib/Registration/`) from Home instead.

## 4. Offer to accept

- The server sends a targeted `ride_offer` on the driver socket. The app records the offer window (`offer_expires_at`, `OfferWindows`) and fetches `GET /driver-rides/available`. The 2 s poll is the fallback.
- `requesting` shows `RequestCard`: the driver's pay and the pickup leg from `driver_offer`, counting down to the server's deadline.
- **Decline** or the timeout sends `POST /driver-rides/{id}/decline`, but only for targeted offers. `ride_offer_expired` (reasons `timeout`, `declined`, `cancelled`, `expired`) removes the card.
- **Accept** sends `POST /driver-rides/{id}/accept`. On success the app remembers the ride (`active_ride_id`), starts chat and call listeners, the cancellation watcher and ARSB telemetry, and the state becomes `arriving`.

## 5. Pickup (`PickupDetailsSheet`, state `arriving`)

- "Heading to pickup" shows navigation, passenger, route and preferences, with chat and call.
- The pickup uses the supplied blue pin. When the passenger's live location is more than 40 m from that pickup, a blue person marker appears at their live position too.
- **Arrive** (enabled near the pickup) sends `POST /driver-rides/{id}/arrived`. The bottom line shows the local free-wait countdown. When the server sends `waiting_fee_started`, that line shows the server's rate instead ("Waiting fee · CAD 0.50/min"). The app never computes the amount: it arrives as `waiting_fee` in the `/start` response.
- **Passenger didn't show up?** is a quiet link under Cancel ride once the driver has arrived. After a confirmation it sends `POST /driver-rides/{id}/no-show`, and the server decides:
  - 404: the feature is off. The link is hidden for the session.
  - 409 `no_show_too_early`: the link counts down from `seconds_left`.
  - 200: the ride closes and the driver sees "No-show recorded".
- **Cancel ride** opens a reason popup and sends `POST /driver-rides/{id}/cancel {reason}`. The server re-matches the rider.
- **Start Ride** sends `POST /driver-rides/{id}/start`. A 403 PIN response asks for the rider's pickup PIN and retries. The state becomes `activeRide`.

## 6. Active ride (`ActiveRideSheet`, state `activeRide`)

- Drop-off navigation, extra stops (`stops/{i}/arrive` and `/depart`), and route and destination changes (`ride_route_updated`).
- **End trip early** sends `end-early` with a reason. **Drop Off Complete** sends `POST /driver-rides/{id}/complete`. The earnings snackbar shows the server's figures.

## 7. Rides that end without the driver

`BookingController._endRideExternally` is shared by:
- the `ride_cancelled` socket frame, which acts immediately;
- the 5 s status poll on `GET /driver-rides/{id}/live`, which is the fallback.

Both use `RideEnding`, worded by `cancelled_by`, `no_show` and `reason`:

| Server says | Driver sees |
|---|---|
| `cancelled_by: passenger` (or an older API that doesn't say) | "The passenger cancelled this ride." |
| `cancelled_by: system` | "Ride cancelled by Riden." (with `reason: stale`: "…it was no longer active.") |
| `no_show: true` | "Marked as no-show" |
| `ended_early` by the passenger | "The passenger ended this ride early" (plus their reason) |
| expired, or closed by ops | "Ride Closed" |

Each ending clears the booking and the map, stops ARSB telemetry and the voice check-in channel, forgets the saved ride, and returns Home to `online`. A ride that ended while the app was closed is reported on the next launch (`checkMissedCancellation`).

## 8. After the ride

- `rating` (`RatingSheet`) rates the passenger. Tapping on returns Home to `offline`, and Go Online starts the next shift.
- Earnings refresh in the background after a completion. **Earnings**, payouts, waybill, driving time and insurance are under Home options (`lib/Home_options/`).
- **Drive report.** When `FeatureFlags.driveReport` is on, the post-drive safety report is polled after the ride. A "report ready" banner and the trip detail sheet (Activities) open it.
