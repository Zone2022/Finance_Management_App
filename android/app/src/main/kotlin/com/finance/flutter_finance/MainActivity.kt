package com.finance.flutter_finance

import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val docs by lazy { Documents(this) }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if(docs.shared()!=null) NotificationListener.channel?.invokeMethod("sharedAvailable",null)
    }
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?){
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode==4173) docs.finish(if(resultCode==RESULT_OK)data?.data else null)
    }

    override fun onResume() {
        super.onResume()
        NotificationListener.reconnectIfNeeded(this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NotificationListener.CHANNEL)
        NotificationListener.channel = channel
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "getPendingPayments" -> result.success(PaymentQueue.pending(this))
                    "getLogs" -> result.success(DiagnosticLog.list(this))
                    "listenerStatus" -> {
                        val authorized = NotificationListener.isAuthorized(this)
                        if (authorized) NotificationListener.reconnectIfNeeded(this)
                        result.success(NotificationListener.health(this))
                    }
                    "clearLogs" -> { DiagnosticLog.clear(this); result.success(null) }
                    "addLog" -> { DiagnosticLog.add(this, call.arguments as String); result.success(null) }
                    "ackPayment" -> {
                        PaymentQueue.acknowledge(this, call.arguments as String)
                        result.success(null)
                    }
                    "openNotificationSettings" -> {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(null)
                    }
                    else -> docs.handle(call,result)
                }
            } catch (e: Exception) {
                result.error("PAYMENT_CHANNEL_ERROR", "通知操作失败，请重试", null)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        NotificationListener.channel?.setMethodCallHandler(null)
        NotificationListener.channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
