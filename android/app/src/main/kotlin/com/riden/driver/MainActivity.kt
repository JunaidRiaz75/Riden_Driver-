package com.riden.driver

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createNotificationChannel()
        createAttentionChannel()
        createStatusChannel()
        // Bridge for the Android Auto surface (see CarBridge / RidenCarAppService).
        carChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "riden/car")
            .also { CarBridge.attach(it) }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        carChannel?.let { CarBridge.detach(it) }
        carChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private var carChannel: MethodChannel? = null

    // Notification channels are immutable once created, so this uses a NEW
    // channel id ("_v2") rather than reusing "high_importance_channel" —
    // devices that already received a notification on the old id would
    // otherwise keep the default system sound forever. Kept only so devices
    // that already registered it keep a working channel; no longer the
    // manifest default (see AndroidManifest's default_notification_channel_id,
    // now RIDEN_STATUS_CHANNEL_ID) and no backend push should target it going
    // forward — ride requests, messages, and alerts now route through the
    // two channels below, split by what the Dart side already calls
    // RidenSnackbar.playAttentionSound() / playStatusChangeSound().
    private fun createNotificationChannel() {
        createSoundChannel(
            id = "high_importance_channel_v2",
            name = "Riden Alerts",
            description = "Ride requests, messages, and important alerts",
            soundRes = R.raw.notification_sound,
        )
    }

    // Attention-required pushes: docqc_retake, document_request, a document
    // expiring, or a lost-item action-required message — the driver needs to
    // do something. Backend must send this push with
    // android.notification.channel_id = RIDEN_ATTENTION_CHANNEL_ID.
    private fun createAttentionChannel() {
        createSoundChannel(
            id = RIDEN_ATTENTION_CHANNEL_ID,
            name = "Riden Attention Needed",
            description = "Documents, lost items, and other action-required alerts",
            soundRes = R.raw.riden_soft_alert,
        )
    }

    // Status-change pushes: tip received, activation approved/rejected,
    // earnings adjustments, a trip-issue reviewed, or anything else without a
    // more specific channel — nothing for the driver to act on, just FYI.
    // Also this app's default channel (see AndroidManifest). Backend should
    // send this push with android.notification.channel_id =
    // RIDEN_STATUS_CHANNEL_ID, or omit it to fall through to the default.
    private fun createStatusChannel() {
        createSoundChannel(
            id = RIDEN_STATUS_CHANNEL_ID,
            name = "Riden Updates",
            description = "Tips, earnings, activation, and other status updates",
            soundRes = R.raw.riden_soft_notification,
        )
    }

    private fun createSoundChannel(id: String, name: String, description: String, soundRes: Int) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val soundUri = Uri.parse("android.resource://$packageName/$soundRes")
        val audioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val channel = NotificationChannel(id, name, NotificationManager.IMPORTANCE_HIGH).apply {
            this.description = description
            setSound(soundUri, audioAttributes)
            enableVibration(true)
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val RIDEN_ATTENTION_CHANNEL_ID = "riden_attention_channel_v1"
        const val RIDEN_STATUS_CHANNEL_ID = "riden_status_channel_v1"
    }
}
