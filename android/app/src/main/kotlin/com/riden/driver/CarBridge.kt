package com.riden.driver

import io.flutter.plugin.common.MethodChannel

/**
 * Shared state + channel between the Flutter engine and the Android Auto
 * screens. Flutter pushes driver/ride state over the `riden/car` channel;
 * the car screens render it and send actions back through the same channel.
 * The contract is documented in docs/CAR_SCREENS.md and built by
 * CarBridgeService.carState (lib/services/car_bridge.dart).
 */
object CarBridge {
    @Volatile var state: Map<String, Any?> = emptyMap()
        private set

    private var channel: MethodChannel? = null

    /** Set by the car session so state pushes re-render the right screen. */
    @Volatile var onStateChanged: (() -> Unit)? = null

    fun attach(channel: MethodChannel) {
        this.channel = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method == "state") {
                @Suppress("UNCHECKED_CAST")
                state = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                onStateChanged?.invoke()
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    /**
     * The Flutter engine is going away (activity closed): drop the channel so
     * the car shows its "open Riden on your phone" state instead of taps that
     * go nowhere. Ignored when a newer engine has already attached [channel].
     */
    fun detach(channel: MethodChannel) {
        if (this.channel !== channel) return
        channel.setMethodCallHandler(null)
        this.channel = null
        state = emptyMap()
        onStateChanged?.invoke()
    }

    /**
     * goOnline / goOffline / acceptRide / declineRide / advanceRide / sendSos /
     * navigate / doneTrip / refresh → handled in Dart. [onResult] gets Dart's
     * reply. cancelRide / endTripEarly pass the selected reason as
     * [arguments] and return null on success or a String on failure.
     */
    fun perform(action: String, onResult: ((Any?) -> Unit)? = null) {
        perform(action, null, onResult)
    }

    fun perform(action: String, arguments: Any?, onResult: ((Any?) -> Unit)? = null) {
        val ch = channel
        if (ch == null) {
            onResult?.invoke(null)
            return
        }
        ch.invokeMethod(action, arguments, object : MethodChannel.Result {
            override fun success(result: Any?) { onResult?.invoke(result) }
            override fun error(code: String, message: String?, details: Any?) {
                onResult?.invoke(null)
            }
            override fun notImplemented() { onResult?.invoke(null) }
        })
    }

    /** Whether the Flutter engine has attached the channel (phone app running). */
    val connected: Boolean get() = channel != null

    val phase: String get() = str("phase").ifEmpty { "idle" }
    val online: Boolean get() = state["online"] as? Boolean ?: false
    fun bool(key: String): Boolean = state[key] as? Boolean ?: false
    fun str(key: String): String = state[key] as? String ?: ""
    fun long(key: String): Long = (state[key] as? Number)?.toLong() ?: 0L
}
