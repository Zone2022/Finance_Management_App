package com.finance.flutter_finance

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import io.flutter.plugin.common.MethodChannel

class NotificationListener : NotificationListenerService() {
    companion object {
        const val CHANNEL = "com.finance/notifications"
        var channel: MethodChannel? = null
        var connected = false
        private var lastRebindRequest = 0L

        fun health(context: Context): Map<String,Any> {
            val prefs = context.getSharedPreferences("health",Context.MODE_PRIVATE)
            val now = System.currentTimeMillis()
            val authorized = isAuthorized(context)
            val live = authorized && connected
            val gap = prefs.getLong("gap",0)
            with(prefs.edit()) {
                if (live) {
                    if (gap != 0L && !prefs.contains("recovered")) putLong("recovered",now)
                    putLong("last",now)
                } else if (gap == 0L || prefs.contains("recovered")) {
                    putLong("gap",now)
                    remove("recovered")
                }
                apply()
            }
            return mapOf("authorized" to authorized,"connected" to live,"gap" to prefs.getLong("gap",0),
                "last" to prefs.getLong("last",0),"recovered" to prefs.getLong("recovered",0))
        }

        fun isAuthorized(context: Context): Boolean {
            val enabled = Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners") ?: ""
            val component = ComponentName(context, NotificationListener::class.java)
            return enabled.split(":").any { ComponentName.unflattenFromString(it) == component }
        }

        // Rebinding is asynchronous. Only onListenerConnected confirms success.
        fun reconnectIfNeeded(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N || connected || !isAuthorized(context)) return
            val now = SystemClock.elapsedRealtime()
            if (lastRebindRequest != 0L && now - lastRebindRequest < 10_000) return
            lastRebindRequest = now
            try {
                requestRebind(ComponentName(context, NotificationListener::class.java))
                DiagnosticLog.add(context, "监听服务未连接，已请求系统重新绑定")
            } catch (e: Exception) {
                DiagnosticLog.add(context, "监听服务重新绑定请求失败，请检查系统权限及后台限制")
            }
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        connected = true
        lastRebindRequest = 0L
        DiagnosticLog.add(this, "通知监听服务已连接")
        health(this)
        channel?.invokeMethod("healthChanged",null)
        try {
            activeNotifications?.forEach { onNotificationPosted(it) }
        } catch (_: Exception) { DiagnosticLog.add(this,"有效通知复查未完成") }
    }

    override fun onListenerDisconnected() {
        connected = false
        health(this)
        channel?.invokeMethod("healthChanged",null)
        DiagnosticLog.add(this, "通知监听服务已断开，请检查系统权限及后台限制")
        super.onListenerDisconnected()
        reconnectIfNeeded(this)
    }

    override fun onDestroy() {
        connected = false
        health(this)
        channel?.invokeMethod("healthChanged",null)
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        super.onNotificationPosted(sbn)
        if (sbn == null) return
        val knownPackages = setOf("com.tencent.mm", "com.eg.android.AlipayGphone", "com.chinamworld.main")
        if (sbn.packageName !in knownPackages) return
        if ((sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return
        val extras = sbn.notification.extras
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val contentText = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: ""
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString() ?: ""
        val lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.map { it.toString() } ?: emptyList()
        // InboxStyle can contain several unrelated transactions: do not combine them.
        val additional = listOfNotNull(
            extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString(),
            extras.getCharSequence(Notification.EXTRA_SUMMARY_TEXT)?.toString()
        ) + if (lines.size == 1) lines else emptyList()
        val candidates = listOf(contentText, bigText) + additional
        val payment = candidates.asSequence().filter { it.isNotBlank() }
            .mapNotNull { PaymentParser.parse(sbn.packageName, title, it, candidates) }.firstOrNull()
        if (payment == null) {
            DiagnosticLog.add(this, "收到 ${sbn.packageName} 通知：未匹配支出格式")
            return
        }
        try {
            val event = mutableMapOf<String, Any>(
                "eventId" to "${sbn.key}:${sbn.postTime}",
                "source" to payment.source, "amount" to payment.amount,
                "merchantName" to payment.merchant, "timestamp" to sbn.postTime
            )
            payment.item?.let { event["item"] = it }
            PaymentQueue.add(this, event)
            DiagnosticLog.add(this, "${sbn.packageName} 支出已加入待导入队列")
            channel?.invokeMethod("notificationsAvailable", null)
        } catch (e: Exception) {
            Log.e("FinanceNotifications", "Unable to persist or signal payment event")
            DiagnosticLog.add(this, "通知暂存或唤醒失败")
        }
    }
}
