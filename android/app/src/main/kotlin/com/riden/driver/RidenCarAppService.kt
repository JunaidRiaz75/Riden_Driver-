package com.riden.driver

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.car.app.CarAppService
import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.ScreenManager
import androidx.car.app.Session
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.CarColor
import androidx.car.app.model.ItemList
import androidx.car.app.model.ListTemplate
import androidx.car.app.model.MessageTemplate
import androidx.car.app.model.Pane
import androidx.car.app.model.PaneTemplate
import androidx.car.app.model.Row
import androidx.car.app.model.Template
import androidx.car.app.validation.HostValidator
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner

/**
 * Android Auto entry point (template app, Phase K Item 6). One screen per
 * ride phase, driven by the `phase` key CarBridgeService pushes:
 *
 *   idle       Go Online / Go Offline + today's net earnings
 *   offer      net estimate, first name + rating, pickup distance / ETA,
 *              Accept / Decline (Accept reads "Check phone" when the offer
 *              needs the phone's risk challenge; Dart never accepts it)
 *   to_pickup  pickup address, Arrived, Navigate (hands off to the car's nav app)
 *   waiting    wait timer, Start Ride
 *   in_ride    drop-off address, Complete Ride, Navigate
 *   complete   net earnings (+ tip) in large text, Done
 *
 * Money is always the driver's own (never the rider's fare). Every active
 * screen keeps the silent SOS in its action strip. Photo checks, chat and
 * settings stay on the phone: the car only shows the one-line notice.
 *
 * Screen stack: the idle screen is the root and at most ONE phase screen sits
 * on top. A phase change pops to root and pushes the new phase, so a whole
 * ride never goes past the host's 5-template step limit; content changes
 * within a phase are same-structure refreshes.
 */
class RidenCarAppService : CarAppService() {

    override fun createHostValidator(): HostValidator {
        // Debuggable builds only: accept any host so the Desktop Head Unit
        // and other test hosts can connect during local development.
        if ((applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            return HostValidator.ALLOW_ALL_HOSTS_VALIDATOR
        }
        // Release: only the official Android Auto / Android Automotive hosts
        // (package name + signing certificate digest, the list shipped in the
        // car-app library). Any other app binding to this service is refused,
        // so it can't read ride details or trigger Accept / SOS.
        return HostValidator.Builder(applicationContext)
            .addAllowedHosts(androidx.car.app.R.array.hosts_allowlist_sample)
            .build()
    }

    override fun onCreateSession(): Session = RidenCarSession()
}

class RidenCarSession : Session() {
    private var shownPhase = "idle"
    private var phaseScreen: PhaseScreen? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onCreateScreen(intent: Intent): Screen {
        // Posted, never run inside a lifecycle callback or a channel call.
        val root = IdleScreen(carContext) { main.post { sync() } }
        CarBridge.onStateChanged = { main.post { sync() } }
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onDestroy(owner: LifecycleOwner) {
                CarBridge.onStateChanged = null
                main.removeCallbacksAndMessages(null)
            }
        })
        // Fresh state and today's figure for the first frame.
        CarBridge.perform("refresh")
        return root
    }

    /** Show the screen for the current phase; refresh it when unchanged. */
    fun sync() {
        val sm = carContext.getCarService(ScreenManager::class.java)
        val phase = CarBridge.phase
        val onTop = phaseScreen
        val phaseIsOnStack = onTop != null && sm.screenStack.contains(onTop)
        // Keep nested ride-option/reason lists on state refreshes in this phase.
        if (phase == shownPhase && (phase == "idle" || phaseIsOnStack)) {
            sm.top.invalidate()
            return
        }
        shownPhase = phase
        sm.popToRoot()
        phaseScreen = null
        if (phase == "idle") {
            sm.top.invalidate()
        } else {
            val s = PhaseScreen(carContext, phase)
            phaseScreen = s
            sm.push(s)
        }
    }
}

// ── shared building blocks ──────────────────────────────────────────────

private fun Screen.action(
    title: String,
    color: CarColor? = null,
    primary: Boolean = false,
    onClick: () -> Unit,
): Action {
    val b = Action.Builder().setTitle(title).setOnClickListener { onClick() }
    if (color != null) b.setBackgroundColor(color)
    // FLAG_PRIMARY needs car API 4; older hosts just get the colour.
    if (primary && carContext.carAppApiLevel >= 4) b.setFlags(Action.FLAG_PRIMARY)
    return b.build()
}

private fun row(title: String, text: String = ""): Row {
    val r = Row.Builder().setTitle(title.ifEmpty { " " })
    if (text.isNotEmpty()) r.addText(text)
    return r.build()
}

/** The silent SOS, always reachable on active screens (one titled action). */
private fun Screen.sosStrip(onMore: (() -> Unit)? = null): ActionStrip {
    val title = CarBridge.str("sosTitle").ifEmpty { "Emergency — alert Riden" }
    // Strip titles are short: "SOS" until an alert is live, then its state.
    val label = if (CarBridge.bool("sosActive")) title else "SOS"
    val strip = ActionStrip.Builder()
    if (onMore != null) {
        strip.addAction(
            Action.Builder()
                .setTitle("More")
                .setOnClickListener { onMore() }
                .build()
        )
    }
    strip.addAction(
        Action.Builder()
            .setTitle(label)
            .setOnClickListener { CarBridge.perform("sendSos") }
            .build()
    )
    return strip.build()
}

private fun Screen.toast(text: String) {
    CarToast.makeText(carContext, text, CarToast.LENGTH_LONG).show()
}

private fun Screen.reportFailure(reply: Any?) {
    if (!CarBridge.connected) toast("Open Riden Driver on your phone")
    else if (reply == false) invalidate() // the actionNotice line explains
}

/** Go Online from the car; a refusal says why (verification pending, no
 *  vehicle, email, outside the area) instead of looking like a dead button.
 *  Dart pushes the reason before it replies. */
private fun Screen.goOnline() {
    CarBridge.perform("goOnline") { reply ->
        if (!CarBridge.connected) {
            toast("Open Riden Driver on your phone")
        } else if (reply != true) {
            toast(CarBridge.str("notice").ifEmpty { "Can't go online. Check Riden Driver on your phone." })
            invalidate()
        }
    }
}

/** "333 Post St, San Francisco, …" → "333 Post St": one short line. */
private fun street(address: String): String =
    address.substringBefore(',').trim().ifEmpty { address }

/** Whole seconds left on the request; 0 with no deadline or once over. */
private fun offerSecondsLeft(): Long {
    val deadline = CarBridge.long("offerDeadlineMs")
    if (deadline <= 0) return 0
    val left = deadline - System.currentTimeMillis()
    return if (left > 0) (left + 999) / 1000 else 0
}

// ── idle (root) ─────────────────────────────────────────────────────────

class IdleScreen(carContext: CarContext, private val onResumeSync: () -> Unit) :
    Screen(carContext) {

    init {
        // Back from a phase screen lands here: put the right phase back.
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onResume(owner: LifecycleOwner) = onResumeSync()
        })
    }

    override fun onGetTemplate(): Template {
        val b = CarBridge
        val pane = Pane.Builder()
        val notice = b.str("notice")
        pane.addRow(
            row(
                if (b.online) "Online" else "Offline",
                when {
                    !b.connected -> "Open Riden Driver on your phone"
                    b.online -> "Waiting for requests"
                    notice.isNotEmpty() -> notice
                    else -> "Go online to get requests"
                }
            )
        )
        val today = b.str("todayEarning")
        if (today.isNotEmpty()) pane.addRow(row("Today  $today", "Your net earnings"))
        pane.addAction(
            if (b.online) {
                action("Go Offline") { b.perform("goOffline") { reportFailure(it) } }
            } else {
                action("Go Online", CarColor.GREEN, primary = true) { goOnline() }
            }
        )
        return PaneTemplate.Builder(pane.build())
            .setTitle("Riden Driver")
            .setHeaderAction(Action.APP_ICON)
            .setActionStrip(sosStrip())
            .build()
    }
}

// ── one screen per ride phase ───────────────────────────────────────────

class PhaseScreen(carContext: CarContext, private val phase: String) : Screen(carContext) {
    private val handler = Handler(Looper.getMainLooper())
    private val tick = object : Runnable {
        override fun run() {
            invalidate()
            handler.postDelayed(this, WAIT_TICK_MS)
        }
    }

    /** The request's countdown in the title, once a second (a same-shape
     *  refresh) until the offer closes; Dart then pushes the next phase. */
    private val offerTick = object : Runnable {
        override fun run() {
            invalidate()
            if (offerSecondsLeft() > 0) handler.postDelayed(this, 1_000L)
        }
    }

    init {
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onStart(owner: LifecycleOwner) {
                if (phase == "waiting") handler.postDelayed(tick, WAIT_TICK_MS)
                if (phase == "offer") handler.postDelayed(offerTick, 1_000L)
            }
            override fun onStop(owner: LifecycleOwner) {
                handler.removeCallbacks(tick)
                handler.removeCallbacks(offerTick)
            }
        })
    }

    override fun onGetTemplate(): Template = when (phase) {
        "offer" -> offer()
        "to_pickup" -> active("To pickup", "Arrived")
        "waiting" -> waiting()
        "in_ride" -> active("On trip", "Complete Ride")
        "complete" -> complete()
        else -> MessageTemplate.Builder("Riden Driver").setHeaderAction(Action.APP_ICON).build()
    }

    private fun titleWithNotice(default: String): String =
        CarBridge.str("actionNotice").ifEmpty { default }

    /** Same request card as CarPlay: the amount alone as the title row with
     *  "est. earning · 2 min away", the pickup street on its own row, the
     *  drop-off with the trip length, then the rider + distance; countdown
     *  in the title. */
    private fun offer(): Template {
        val b = CarBridge
        val name = b.str("passengerName")
        val rating = b.str("passengerRating")
        val who = listOf(name.ifEmpty { "New rider" }, if (rating.isEmpty()) "" else "★ $rating")
            .filter { it.isNotEmpty() }.joinToString(" ")
        val dist = b.str("pickupDistance")
        val eta = b.str("pickupEta")
        val earning = b.str("earning")
        val away = when {
            eta.isNotEmpty() -> "$eta away"
            dist.isNotEmpty() -> "$dist away"
            else -> ""
        }
        val pickup = street(b.str("pickupAddress").ifEmpty { b.str("pickupTitle") })
        val drop = street(b.str("dropAddress"))
        val phoneCheck = b.bool("requestPhoneCheck")
        val pane = Pane.Builder()
            .addRow(row(earning.ifEmpty { "—" },
                listOf(if (earning.isEmpty()) "" else "est. earning", away)
                    .filter { it.isNotEmpty() }.joinToString(" · ")))
            .addRow(row(if (pickup.isEmpty()) "Pickup" else "Pickup: $pickup"))
        if (drop.isNotEmpty()) pane.addRow(row("Drop-off: $drop", b.str("tripLine")))
        // Last: a host with a lower pane-row limit drops the rider first.
        pane.addRow(row(who, if (dist.isEmpty()) "" else "$dist to pickup"))
        pane
            .addAction(
                // Same slot either way (a refresh, not a new template). Dart
                // refuses a challenged offer, so this never accepts it.
                action(
                    if (phoneCheck) "Check phone" else "Accept",
                    if (phoneCheck) null else CarColor.GREEN,
                    primary = !phoneCheck,
                ) { b.perform("acceptRide") { reportFailure(it) } }
            )
            .addAction(action("Decline", CarColor.RED) { b.perform("declineRide") })
        val left = offerSecondsLeft()
        val title = when {
            phoneCheck -> "Check your phone to accept"
            else -> titleWithNotice(if (left > 0) "New request · $left s" else "New request")
        }
        return PaneTemplate.Builder(pane.build())
            .setTitle(title)
            .setHeaderAction(Action.APP_ICON)
            .setActionStrip(sosStrip())
            .build()
    }

    private fun active(title: String, primary: String): Template {
        val b = CarBridge
        val pane = Pane.Builder()
            .addRow(row(b.str("address").ifEmpty { b.str("addressLabel") }, b.str("addressLabel")))
            .addRow(row(b.str("earning").ifEmpty { "—" }, "Your est. earning"))
            .addAction(action(primary, CarColor.GREEN, primary = true) {
                b.perform("advanceRide") { reportFailure(it) }
            })
        if (b.bool("canNavigate")) {
            pane.addAction(action("Navigate", CarColor.BLUE) { navigate() })
        }
        return PaneTemplate.Builder(pane.build())
            .setTitle(titleWithNotice(title))
            .setHeaderAction(Action.APP_ICON)
            .setActionStrip(rideActionStrip())
            .build()
    }

    private fun waiting(): Template {
        val b = CarBridge
        val since = b.long("waitingSinceMs")
        val min = if (since > 0) (System.currentTimeMillis() - since) / 60_000 else -1
        val waited = when {
            min < 0 -> "At pickup"
            min < 1 -> "Waiting  <1 min"
            else -> "Waiting  $min min"
        }
        val pane = Pane.Builder()
            .addRow(row(waited, b.str("address")))
            .addAction(action("Start Ride", CarColor.GREEN, primary = true) {
                b.perform("advanceRide") { reportFailure(it) }
            })
        return PaneTemplate.Builder(pane.build())
            .setTitle(titleWithNotice("At pickup"))
            .setHeaderAction(Action.APP_ICON)
            .setActionStrip(rideActionStrip())
            .build()
    }

    private fun rideActionStrip(): ActionStrip {
        val hasRideOptions =
            CarBridge.bool("canCancel") || CarBridge.bool("canEndEarly")
        return if (hasRideOptions) {
            sosStrip { showRideOptions() }
        } else {
            sosStrip()
        }
    }

    private fun showRideOptions() {
        val options = mutableListOf<String>()
        if (CarBridge.bool("canCancel")) options.add("Cancel ride")
        if (CarBridge.bool("canEndEarly")) options.add("End trip early")
        if (options.isEmpty()) return
        carContext.getCarService(ScreenManager::class.java).push(
            ChoiceScreen(carContext, "Ride options", options) { choice ->
                when (choice) {
                    "Cancel ride" -> showReasons(
                        "cancelRide",
                        "Cancel ride",
                        listOf("Passenger emergency", "Vehicle breakdown", "Safety concerns", "Other"),
                    )
                    "End trip early" -> showReasons(
                        "endTripEarly",
                        "End trip early",
                        listOf("Passenger request", "Emergency", "Other"),
                    )
                }
            }
        )
    }

    private fun showReasons(method: String, title: String, reasons: List<String>) {
        val screenManager = carContext.getCarService(ScreenManager::class.java)
        screenManager.push(ChoiceScreen(carContext, title, reasons) { reason ->
            screenManager.pop()
            screenManager.pop()
            CarBridge.perform(method, reason) { result ->
                if (result is String) toast(result)
            }
        })
    }

    private fun complete(): Template {
        val b = CarBridge
        val tip = b.str("completedTip")
        val message = b.str("completedNet") + if (tip.isEmpty()) "" else "\n+ $tip tip"
        return MessageTemplate.Builder(message)
            .setTitle("Trip complete")
            .setHeaderAction(Action.APP_ICON)
            .addAction(action("Done", CarColor.GREEN, primary = true) { b.perform("doneTrip") })
            .build()
    }

    /** Hand the leg to the car's navigation app (Google Maps, Waze, ...). */
    private fun navigate() {
        CarBridge.perform("navigate") { reply ->
            val t = reply as? Map<*, *>
            val lat = (t?.get("lat") as? Number)?.toDouble()
            val lng = (t?.get("lng") as? Number)?.toDouble()
            if (lat == null || lng == null) {
                toast("No address to navigate to")
                return@perform
            }
            try {
                carContext.startCarApp(
                    Intent(CarContext.ACTION_NAVIGATE, Uri.parse("geo:0,0?q=$lat,$lng"))
                )
            } catch (e: Exception) {
                toast("No navigation app available")
            }
        }

    }

    companion object {
        /** Minute-resolution timer: refresh often enough to stay current
         *  without hammering the host with template refreshes. */
        private const val WAIT_TICK_MS = 15_000L
    }
}

private class ChoiceScreen(
    carContext: CarContext,
    private val title: String,
    private val choices: List<String>,
    private val onChoice: (String) -> Unit,
) : Screen(carContext) {
    override fun onGetTemplate(): Template {
        val list = ItemList.Builder()
        choices.forEach { choice ->
            list.addItem(
                Row.Builder()
                    .setTitle(choice)
                    .setOnClickListener { onChoice(choice) }
                    .build()
            )
        }
        return ListTemplate.Builder()
            .setTitle(title)
            .setHeaderAction(Action.BACK)
            .setSingleList(list.build())
            .build()
    }
}
