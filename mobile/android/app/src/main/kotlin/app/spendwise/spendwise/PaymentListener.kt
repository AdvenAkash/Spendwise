package app.spendwise.spendwise

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

// Keep the inbox ephemeral. No merchant names, original text or identifiers leave the service.
class PaymentListener : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val source = sbn.packageName
        if (source !in allowed || source !in enabled(this)) return
        val n = sbn.notification
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val extras = n.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE) ?: ""
        val body = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
            ?: extras.getCharSequence(Notification.EXTRA_TEXT) ?: ""
        val match = PaymentPattern.parse("$title $body") ?: return
        val now = System.currentTimeMillis()
        prune(now)
        if (queue.any { it["source"] == source && it["value"] == match.first &&
                it["income"] == match.second && now - (it["time"] as Long) < 90000L }) return
        if (queue.size >= 40) queue.removeAt(0)
        queue.add(mapOf("id" to UUID.randomUUID().toString(), "source" to source,
            "value" to match.first, "income" to match.second, "time" to now))
    }

    override fun onListenerDisconnected() {
        queue.clear()
    }

    companion object {
        private val allowed = mapOf(
            "com.google.android.apps.nbu.paisa.user" to "Google Pay",
            "com.phonepe.app" to "PhonePe", "net.one97.paytm" to "Paytm",
            "com.snapwork.hdfc" to "HDFC Bank", "com.csam.icici.bank.imobile" to "iMobile",
            "com.sbi.lotusintouch" to "YONO SBI"
        )
        private val queue = mutableListOf<Map<String, Any>>()
        private fun prune(now: Long) {
            queue.removeAll { now - (it["time"] as Long) !in 0L..86400000L }
        }
        private fun prefs(ctx: Context) = ctx.getSharedPreferences("payment_sources", Context.MODE_PRIVATE)
        private fun enabled(ctx: Context) = prefs(ctx).getStringSet("selected", emptySet()).orEmpty()
        private fun granted(ctx: Context): Boolean {
            val component = ComponentName(ctx, PaymentListener::class.java)
            return Settings.Secure.getString(ctx.contentResolver, "enabled_notification_listeners")
                .orEmpty().split(':').any { ComponentName.unflattenFromString(it) == component }
        }
        fun clear(ctx: Context) {
            queue.clear()
            prefs(ctx).edit().remove("selected").apply()
        }
        fun bind(ctx: Context, messenger: BinaryMessenger) {
            MethodChannel(messenger, "spendwise/payments").setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "clear" -> {
                            clear(ctx)
                            result.success(null)
                        }
                        "access" -> {
                            ctx.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                            result.success(null)
                        }
                        "read" -> {
                            val access = granted(ctx)
                            if (!access) queue.clear()
                            prune(System.currentTimeMillis())
                            result.success(mapOf("access" to access, "sources" to allowed,
                                "selected" to enabled(ctx).toList(), "items" to queue.toList()))
                        }
                        "select" -> {
                            val selected = (call.arguments as List<*>).filterIsInstance<String>()
                                .filter { it in allowed }.toSet()
                            queue.removeAll { it["source"] as String !in selected }
                            prefs(ctx).edit().putStringSet("selected", selected).apply()
                            result.success(null)
                        }
                        "dismiss" -> {
                            queue.removeAll { it["id"] == call.arguments }
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("unavailable", "Notification settings unavailable", null)
                }
            }
        }
    }
}
